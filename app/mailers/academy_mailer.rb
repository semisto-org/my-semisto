# Academio (emails automatiques) — emails du cycle de vie d'une inscription. B1 :
# la confirmation d'inscription (envoyée à la soumission du formulaire public, si le
# TYPE d'activité l'active). Les emails programmés (rappel J-7, relance solde, feedback)
# arrivent avec le job récurrent (B2), via le même mailer.
class AcademyMailer < ApplicationMailer
  helper AdministratioHelper # eur_cents pour formater les montants
  # 2026-12-22 : la phrase du reste à régler, selon le moyen choisi au formulaire.
  helper do
    def pending_payment_key(method)
      case method
      when "transfer" then "mailers.academy.confirmation.pending_transfer"
      when "card", "bancontact" then "mailers.academy.confirmation.pending_online"
      else "mailers.academy.confirmation.pending_link"
      end
    end
  end

  # La boîte de la coordination Academy : en copie des e-mails d'échéancier, et
  # adresse de réponse — « réponds à cet e-mail » doit arriver à quelqu'un.
  ACADEMY_INBOX = ExperienceMailer::ACADEMY_INBOX
  # Confirmation d'inscription — envoyée au contact du participant.
  def registration_confirmation(participant)
    @participant = participant
    @contact = participant.contact
    @activity = participant.recording&.bucket
    return if @contact&.email.blank? || @activity.nil?

    @category = participant.participant_category
    @packs = participant.registration_packs.includes(:training_pack)
    # #1076 — l'accompagnant·e d'un pack ne doit rien : sa catégorie n'est que
    # l'étiquette de son siège. Lui envoyer « Participation — 980,00 € » était une
    # demande de paiement adressée à quelqu'un dont la place était déjà réglée.
    @covered_by = participant.pack_payer_name if participant.covered_by_pack?
    @sessions = upcoming_sessions(@activity)
    @amount_due_cents = @participant.expected_cents
    @pending_cents = @participant.payments.where(status: "pending").sum(:amount_cents)
    # 2026-12-24 : ce qui est déjà encaissé se dit, en clair. Tout est réglé : plus
    # aucune phrase ni bouton de paiement.
    @paid_cents = @participant.paid_cents
    @remaining_cents = [ @amount_due_cents - @paid_cents, 0 ].max
    @settled = @paid_cents.positive? && @remaining_cents.zero? && (@amount_due_cents.positive? || @pending_cents.zero?)
    @pending_cents = 0 if @settled
    # 2026-12-22 : « On te recontacte pour le paiement » était faux dès que la
    # personne avait choisi un moyen en ligne (virement Stripe compris). La phrase
    # suit le moyen choisi et donne le lien de paiement, qui rouvre la page Stripe
    # ou redonne l'IBAN et la communication d'un virement déjà validé.
    @payment_method = participant.form_data.to_h["payment_method"].to_s.presence
    @pending_payment = @participant.payments.where(status: "pending").order(:created_at, :id).last
    ask_only_the_installment_due(participant.payment_plan) if participant.payment_plan&.self_service?
    @pay_url = Payment.page_url(@pending_payment.pay_token) if @pending_payment&.pay_token.present? && Stripe.configured?
    @my_semisto_url = one_click_url(participant, @activity)
    # Semisto Experience — l'adresse relais pour écrire au formateur.
    @experience_relay = ExperienceRelay.for_participant(participant)

    mail(to: @contact.email, subject: t("mailers.academy.confirmation.subject", activity: @activity.name))
  end

  # Lien de paiement — envoie au contact le lien vers la page de paiement en ligne
  # (`/pay/:token`) d'un Payment en attente. Déclenché depuis l'admin (paylink).
  def payment_link(payment)
    @payment = payment
    @participant = payment.participant
    @contact = @participant&.contact
    @activity = @participant&.recording&.bucket
    return if @contact&.email.blank? || @activity.nil? || !payment.payable?

    @amount_cents = payment.amount_cents
    @pay_url = public_payment_url(payment.pay_token)

    mail(to: @contact.email, subject: t("mailers.academy.payment_link.subject", activity: @activity.name))
  end

  # #1077 — RELANCE D'UN ACOMPTE LAISSÉ EN ATTENTE, à J+7 puis J+21 après
  # l'inscription. Le formulaire public crée l'inscription AVANT le paiement : qui
  # ferme la page, ou choisit le virement et ne vire pas, n'entendait plus jamais
  # parler de rien — six semaines pour Valère Svensson. Même ton que `balance_reminder`,
  # avec ce qu'il faut pour agir : le montant, le lien de paiement, et un mot sur le
  # délai du virement bancaire, qui est la première cause de « j'ai pourtant payé ».
  #
  # La PÉRIODE CALME (`User#quiet_email?`) ne s'applique pas ici : elle garde les
  # NOTIFICATIONS D'ACTIVITÉ adressées aux membres du hub pendant que Michael prépare
  # les projets. Ce message-ci part à un CONTACT, sur un flux d'affaires — comme la
  # confirmation d'inscription et le lien de paiement, qui n'ont jamais été gardés
  # par elle non plus.
  def deposit_reminder(payment)
    @payment = payment
    @participant = payment.participant
    @contact = @participant&.contact
    @activity = @participant&.recording&.bucket
    return if @contact&.email.blank? || @activity.nil? || !payment.payable?

    @amount_cents = payment.amount_cents
    @pay_url = public_payment_url(payment.pay_token)
    @waiting_days = @participant.awaiting_deposit_days
    @next_session = upcoming_sessions(@activity).first

    mail(to: @contact.email, subject: t("mailers.academy.deposit_reminder.subject", activity: @activity.name))
  end

  # ÉCHÉANCIER (2026-10-20) — l'échéancier convenu, envoyé à la main par la
  # coordination dès qu'il est posé : la personne a sous les yeux ce qu'elle a
  # accepté, et le lien pour régler la première échéance due.
  def payment_plan(plan)
    return unless prepare_plan(plan)

    @installment = plan.next_due_installment
    @pay_url = pay_url_for(@installment)
    mail(to: @contact.email, cc: ACADEMY_INBOX, reply_to: ACADEMY_INBOX,
         subject: t("echeancier.mail.plan.subject", activity: @activity.name))
  end

  # ÉCHÉANCIER — le rappel d'UNE échéance : `upcoming` une semaine avant,
  # `overdue` quelques jours après si rien n'est arrivé. Copie à la coordination,
  # qui voit ainsi passer chaque relance sans avoir à la faire.
  def installment_reminder(installment, stage)
    return unless prepare_plan(installment.payment_plan)
    return if installment.paid?

    @installment = installment
    @stage = stage.to_s
    @pay_url = pay_url_for(installment)
    # Prélèvement automatique (2026-12-16) : sur quoi la mensualité est prélevée.
    @method_label = installment.payment_plan.payment_method_label.presence ||
                    t("echeancier.mail.self_service.method_fallback")
    @debit = @stage.start_with?("debit_")
    mail(to: @contact.email, cc: ACADEMY_INBOX, reply_to: ACADEMY_INBOX,
         subject: t("echeancier.mail.#{@stage}.subject", activity: @activity.name,
                    amount: view_context.eur_cents(installment.remaining_cents),
                    date: installment.due_on ? l(installment.due_on, format: "%-d %B") : ""))
  end

  # Paiement en plusieurs fois (2026-12-16) — le reçu d'une mensualité arrivée
  # (la première est dans la confirmation d'inscription).
  def installment_receipt(installment)
    return unless prepare_plan(installment.payment_plan)

    @plan.reset_coverage!
    @installment = installment
    @paid_cents = [ @participant.paid_cents, @plan.total_cents ].min
    @next = @plan.payment_installments.find { |i| i.due_on.present? && !i.paid? }
    mail(to: @contact.email, reply_to: ACADEMY_INBOX,
         subject: t("echeancier.mail.receipt.subject", activity: @activity.name))
  end

  # Paiement en plusieurs fois — à la coordination : une mensualité reste impayée
  # 14 jours après son échéance, malgré les deux essais et les relances.
  def installment_alert(installment)
    @plan = installment.payment_plan
    @participant = @plan.participant
    @activity = @participant.recording&.bucket
    return if @activity.nil?

    @installment = installment
    @days = Academio::InstallmentDebits::ALERT_AFTER_DAYS
    @name = @participant.contact&.civil_name.to_s
    path = @participant.recording && LinkV2.session_page(@participant.recording)
    @url = path && root_url.chomp("/") + LinkV2::BASE + path
    mail(to: ACADEMY_INBOX,
         subject: t("echeancier.mail.alert.subject", days: @days, name: @name, activity: @activity.name))
  end

  # Rappel J-7 avant une séance, avec la logistique (point de RDV, à emporter, etc.).
  def session_reminder(participant, session)
    @participant = participant
    @contact = participant.contact
    @activity = participant.recording&.bucket
    @session = session
    return if @contact&.email.blank? || @activity.nil? || session.nil?

    @my_semisto_url = one_click_url(participant, @activity)

    mail(to: @contact.email, subject: t("mailers.academy.reminder.subject",
      activity: @activity.name, date: l(session.starts_at.to_date, format: "%-d %B")))
  end

  # Relance : un solde reste à régler.
  def balance_reminder(participant, _session = nil)
    @participant = participant
    @contact = participant.contact
    @activity = participant.recording&.bucket
    @pending_cents = participant.payments.where(status: "pending").sum(:amount_cents)
    return if @contact&.email.blank? || @activity.nil? || @pending_cents.to_i.zero?

    mail(to: @contact.email, subject: t("mailers.academy.balance.subject", activity: @activity.name))
  end

  # Demande de retour après une séance.
  def feedback_request(participant, session)
    @participant = participant
    @contact = participant.contact
    @activity = participant.recording&.bucket
    @session = session
    return if @contact&.email.blank? || @activity.nil?

    # Le formulaire d'avis, sans connexion (2026-10-19).
    @feedback_url = public_session_feedback_url(SessionFeedback.public_token(participant, session))
    mail(to: @contact.email, subject: t("mailers.academy.feedback.subject", activity: @activity.name))
  end

  private

  # Payée en plusieurs fois au formulaire : le calendrier de l'e-mail annonce déjà
  # les mensualités à venir. On ne réclame que celle qui est due, avec SON lien ;
  # avant (2027-01-02), l'e-mail réclamait tout le solde et ouvrait la dernière.
  def ask_only_the_installment_due(plan)
    due = plan.next_due_installment
    due = nil if due&.due_on.present? && due.due_on > Date.current
    @pending_payment = due&.payment
    @pending_cents = due ? due.remaining_cents : 0
  end

  def prepare_plan(plan)
    @plan = plan
    @participant = plan&.participant
    @contact = @participant&.contact
    @activity = @participant&.recording&.bucket
    @contact&.email.present? && @activity.present? && @participant.status != "cancelled"
  end

  def pay_url_for(installment)
    payment = installment&.payable_payment
    payment && public_payment_url(payment.pay_token)
  end

  # ISC-281 — lien « un clic » 21 j vers la fiche activité du portail My Semisto,
  # embarqué dans les emails Academio. Le membre est résolu depuis le contact du
  # participant : lien CRM explicite (contact.member) sinon création par email
  # (même mécanique idempotente que Member.backfill_from_users!). Renvoie nil si le
  # contact n'a pas d'email (rien à afficher).
  def one_click_url(participant, activity)
    contact = participant.contact
    return nil if contact&.email.blank? || activity.nil?

    member = contact.member || Member.for_email!(contact.email, name: contact.civil_name) # #1176 (ISC-1103)
    # Epic #355 P6 — pas de bloc portail si la personne n'est pas membre de l'ASBL
    # (le gate est l'adhésion) : l'email s'affiche sans bouton « Accéder à My Semisto ».
    return nil unless member.asbl_member?

    redirect = "/academy/#{activity.id}"
    token    = MySemisto::Token.generate_one_click_token(member, redirect: redirect)
    MySemisto::Routing.verify_url(token: token, redirect: redirect)
  end

  # Séances à venir de l'activité (ScheduleEntry), triées par date.
  def upcoming_sessions(activity)
    Recording.where(recordable_type: "ScheduleEntry", bucket_id: activity.id, status: "active")
             .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
             .where("se.starts_at >= ?", Time.current.beginning_of_day)
             .order(Arel.sql("se.starts_at ASC"))
             .preload(:recordable).limit(20).map(&:recordable)
  end
end
