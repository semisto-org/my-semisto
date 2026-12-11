class ParticipantsController < ApplicationController
  include RegistrationEditable

  before_action :require_hub

  def create
    list = visible_recording!("ParticipantList", params[:participant_list_id])
    p = params.require(:participant).permit(:first_name, :last_name, :email, :participant_category_id, :status)

    category = p[:participant_category_id].present? ? visible_recording!("ParticipantCategory", p[:participant_category_id]).recordable : nil
    Participant.register_manually!(
      list: list, creator: Current.user, first_name: p[:first_name], last_name: p[:last_name],
      email: p[:email], category: category, status: p[:status]
    )
    redirect_to participant_list_path(list), notice: t("flash.participants.registered")
  rescue ActiveRecord::RecordInvalid => e
    # #704 — l'invariant de spine refuse un doublon d'inscription. L'équipe voit
    # pourquoi, sur la liste, plutôt qu'une page 500 qui ne dit rien.
    redirect_to participant_list_path(list), alert: e.record.errors.full_messages.to_sentence
  end

  # inc. 5 — édition de l'inscription (statut, catégorie, covoiturage, départ,
  # consentement photo, note interne). Le participant est un recordable.
  def edit
    # v2 (2026-12) : la fiche d'une inscription est un écran React : `/app/academy/sessions/:liste/registrations/:id`
    # pour une activité (session Academy), `/app/projets/:projet/participants/:liste/inscriptions/:id` pour un outil
    # Participants posé sur un autre projet (`LienV2.page_de_session` et `page_de_participants` le disent). Redirigée
    # APRÈS la garde de la spine (`visible_recording!`, hub compris) : un autre hub ou un projet fermé reste un 404.
    # `?ancienne=1`, un cadre Turbo et la prise d'identité gardent la page v1, comme un gabarit, le projet du Builder
    # et un outil éteint ou masqué (l'écran React y répondrait 404).
    recording = visible_recording!("Participant", params[:id])
    if !turbo_frame_request? && (LienV2.page_de_session(recording) || LienV2.page_de_participants(recording))
      # `projet` est toujours posé (ou retiré) ici : jamais celui de la requête.
      return if redirige_ecran_du_hub_vers_react(id: recording.id, liste: recording.root_recording.id,
                                                 projet: (recording.bucket.academy? ? nil : recording.bucket_id))
    end

    load_registration!(params[:id])
  end

  # Paylink — crée un Payment en attente pour le montant restant dû (dû − déjà payé),
  # afin de pouvoir en envoyer/copier le lien de paiement.
  def create_payment
    recording = visible_recording!("Participant", params[:id])
    if recording.recordable.create_balance_payment!
      redirect_to fiche_path(recording), notice: t("flash.participants.payment_created")
    else
      redirect_to fiche_path(recording), alert: t("flash.participants.nothing_due")
    end
  rescue Participant::BalancePaymentRefused => e
    redirect_to fiche_path(recording), alert: e.message
  end

  # Paylink — envoie par e-mail au contact le lien de paiement du Payment en attente.
  def send_payment_link
    recording = visible_recording!("Participant", params[:id])
    participant = recording.recordable
    # La trace (#1018) et l'envoi vivent au modèle — partagés avec l'API.
    if participant.send_payment_link!
      redirect_to fiche_path(recording), notice: t("flash.participants.payment_link_sent", email: participant.contact.email)
    else
      redirect_to fiche_path(recording), alert: t("flash.participants.no_pending_payment")
    end
  end

  # #1077 — RELANCER L'ACOMPTE, tout de suite, depuis la ligne de l'inscription.
  # Le job le fait à J+7 et J+21 ; ce geste-ci sert le cas où la coordination sait
  # quelque chose que le calendrier ignore (« je viens de l'avoir au téléphone »).
  # Même e-mail, même journal. L'idempotence est JOURNALIÈRE et non définitive :
  # relancer quelqu'un la semaine suivante est légitime, deux fois dans l'après-midi
  # ne l'est pas. Le retour se fait sur la LISTE — c'est de là que part le geste.
  def remind_deposit
    recording = visible_recording!("Participant", params[:id])
    participant = recording.recordable

    case participant.remind_deposit!
    when :nothing_to_remind
      redirect_to participant_list_path(recording.parent), alert: t("flash.participants.nothing_to_remind")
    when :already_today
      redirect_to participant_list_path(recording.parent), alert: t("flash.participants.deposit_reminder_already_today")
    else
      redirect_to participant_list_path(recording.parent),
        notice: t("flash.participants.deposit_reminder_sent", email: participant.contact.email)
    end
  end

  # #1018 (ISC-857) — RENVOYER LA CONFIRMATION D'INSCRIPTION.
  #
  # « Je n'ai rien reçu » est la phrase la plus fréquente du support d'une
  # formation, et jusqu'ici la seule réponse possible était de bricoler depuis la
  # console. Le geste renvoie l'email TEL QUEL et journalise une ligne MANUELLE :
  # l'idempotence de la confirmation automatique (posée par l'inscription
  # publique) n'est ni consommée ni rendue — le cycle de vie continue de ne
  # jamais renvoyer de son côté.
  #
  # POST seulement, résolu par le participant VISIBLE : un email réel ne part
  # jamais d'un GET, ni d'un identifiant porté par la requête.
  def resend_confirmation
    recording = visible_recording!("Participant", params[:id])
    participant = recording.recordable
    # #1170 (ISC-1072) — LA TRACE D'ABORD, L'ENVOI ENSUITE, et ce n'est pas
    # cosmétique : la trace traverse la garde d'écriture du modèle, et un effet
    # qu'on ne peut pas reprendre (un e-mail parti) ne précède jamais l'écriture
    # qui l'autorise. L'ordre est tenu par `Participant#resend_confirmation!`.
    if participant.resend_confirmation!
      redirect_to fiche_path(recording), notice: t("flash.participants.confirmation_resent", email: participant.contact.email)
    else
      redirect_to fiche_path(recording), alert: t("flash.participants.no_email")
    end
  end

  # Rembourser un paiement encaissé, depuis la fiche d'inscription. Le geste est celui
  # du modèle (Stripe, ou `manual` pour un remboursement fait depuis la banque) ; la
  # confirmation est demandée à l'écran — c'est irréversible. Le paiement est cherché
  # PAR l'inscription visible : un id de paiement d'un autre hub tombe en 404.
  def refund_payment
    recording = visible_recording!("Participant", params[:id])
    payment = recording.recordable.payments.find(params[:payment_id])
    payment.refund!(manual: params[:manual].present?)
    redirect_to fiche_path(recording), notice: t("flash.payments.refunded", amount: helpers.eur_cents(payment.amount_cents))
  rescue Payment::NotRefundable => e
    redirect_to fiche_path(recording), alert: e.message
  end

  def update
    recording = visible_recording!("Participant", params[:id])
    participant = recording.recordable
    p = registration_params
    category = p[:participant_category_id].present? ? visible_recording!("ParticipantCategory", p[:participant_category_id]).recordable : nil
    participant.update!(p.except(:participant_category_id).merge(participant_category: category))
    redirect_to participant_list_path(recording.parent), notice: t("flash.participants.updated")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to participant_list_path(recording.parent), alert: e.record.errors.full_messages.to_sentence
  end

  private

  # La fiche d'où part un geste : la page v1 demandée en `?ancienne=1` (bancs) y revient ; sinon l'écran React.
  def fiche_path(recording) = edit_participant_path(recording, ancienne: params[:ancienne].presence)

  def registration_params
    params.require(:participant).permit(:participant_category_id, *Participant::EDITABLE_ATTRIBUTES)
  end
end
