# v2 : la page d'une session, onglet « Inscrit·es » (`GET /api/v1/my/academy/sessions/:id`),
# sérialisée depuis `Academio::PageSession`. Les libellés viennent de la v1
# (i18n) et sortent traduits ; les liens mènent aux écrans v1 tant que leur
# version React n'existe pas (les autres onglets, les réglages).
#
# `lecture` dit que la personne ne fait que LIRE la session (projet ouvert au
# hub, pas membre) : l'écran n'offre alors aucun geste, comme la v1.
#
# Le même JSON sert la liste d'un outil Participants posé sur un projet qui n'est PAS
# une session Academy (`GET /api/v1/my/participant_lists/:id`, ancien outil que la v2
# ne sait plus poser) : `outil` y dit le projet, et tout ce qui est propre à une session
# (parcours, type, dates, onglets, prix, lien d'inscription publique, e-mails prévus)
# sort neutre ; les fiches mènent à `/app/projects/:projet/participants/:liste/registrations/:id`.
class AcademySessionResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_session

  attribute(:id) { |p| p.list.id }
  attribute(:lecture) { |p| params[:lecture] ? true : false }
  attribute(:outil) { |p| self.class.outil(p) }
  attribute(:session) { |p| p.activity.academy? ? self.class.session(p) : self.class.session_sans_parcours(p) }
  attribute(:onglets) { |p| p.activity.academy? ? self.class.onglets(p, params[:lecture]) : [] }
  attribute(:reglages) { |p| params[:lecture] || !p.activity.academy? ? nil : "/app/academy/sessions/#{p.list.id}/settings" }

  attribute :places do |p|
    capacite = p.capacite
    {
      prises: p.places.taken,
      capacite: capacite,
      libres: capacite && [ capacite - p.places.occupied, 0 ].max,
      en_attente_acompte: p.places.awaiting
    }
  end

  attribute :prix do |p|
    base = p.categories.first&.recordable
    tva = p.activity.vat_rate.to_d
    {
      base_cents: base&.price_cents,
      acompte_cents: base&.deposit_cents.to_i.positive? ? base.deposit_cents : nil,
      tva: tva.positive? ? tva.to_f : nil,
      autres_tarifs: [ p.categories.size - 1, 0 ].max,
      packs: p.packs,
      modifier: params[:lecture] || !p.activity.academy? ? nil : "/app/academy/sessions/#{p.list.id}/pricing"
    }
  end

  attribute :resume do |p|
    {
      inscriptions: p.recs.size,
      confirmees: p.groupes.fetch("confirmed", []).size,
      a_confirmer: p.groupes.fetch("registered", []).size,
      liste_attente: p.liste_attente.size,
      encaisse_cents: p.encaisse_cents,
      attendu_cents: p.attendu_cents,
      reste_cents: p.attendu_cents - p.encaisse_cents,
      reste_partiel: p.reste_partiel,
      reste_sans_paiement: p.reste_sans_paiement
    }
  end

  attribute(:inscriptions) { |p| self.class.lignes(p, p.inscriptions) }
  attribute(:a_traiter) { |p| self.class.lignes(p, p.a_traiter) }
  attribute(:liste_attente) { |p| self.class.lignes(p, p.liste_attente) }
  attribute(:annulees) { |p| self.class.lignes(p, p.annulees) }
  attribute(:jours_a_traiter) { |_| Participant::STALE_DEPOSIT_DAYS }

  # Ce que les gestes de la page proposent (A2b), avec les libellés de la v1 :
  # les tarifs (id de RECORDING, comme le formulaire v1), les statuts d'une
  # inscription et les genres de paiement. Rien pour qui ne fait que lire.
  attribute :formulaire do |p|
    next nil if params[:lecture]

    {
      tarifs: p.categories.map { |c| { id: c.id, libelle: c.recordable.label } },
      statuts: Participant::STATUSES.map { |st| { cle: st, libelle: I18n.t("academio.participant_status.#{st}") } },
      genres_paiement: Payment::KINDS.map { |k| { cle: k, libelle: I18n.t("academio.payments.kind.#{k}") } },
      payment_methods: Payment::ENTRY_METHODS.map { |m| { key: m, label: I18n.t("academio.payment_methods.#{m}") } },
      # The automatic reminders of a payment plan, as the v1 hint says them.
      plan_reminder_days: { before: PaymentInstallment::UPCOMING_LEAD_DAYS, after: PaymentInstallment::OVERDUE_LAG_DAYS },
      # La boîte Academy en copie de l'échéancier et de ses rappels (`AcademyMailer::ACADEMY_INBOX`).
      plan_cc_email: AcademyMailer::ACADEMY_INBOX
    }
  end

  attribute :inscription_publique do |p|
    # Un outil Participants hors session n'a ni mode ni lien d'inscription publique : rien n'est lu, rien n'est écrit
    # (`liste_inscription` pose son jeton à la demande).
    next { mode: "", mode_libelle: "", lien: nil, apercu: nil } unless p.activity.academy?

    liste = p.liste_inscription
    ouverte = liste.registration_open?
    # The setting can stay « open » after the sessions are over, or after a
    # cancellation. The badge and the link follow what the public form accepts.
    mode = p.activity.registration_mode.to_s
    if mode == "open" && !ouverte
      mode = p.activity.academy_sessions_past? ? "past" : "closed"
    end
    jeton = ouverte ? liste.registration_token.presence : nil
    {
      mode: mode,
      mode_libelle: mode == "past" ? I18n.t("academio.registration.past_status") : I18n.t("academio.registration_mode.#{mode}", default: mode),
      lien: jeton && "#{params[:base_url]}#{CHEMINS.public_inscription_path(jeton)}",
      apercu: jeton && CHEMINS.public_inscription_path(jeton)
    }
  end

  attribute :emails_auto do |p|
    next { prevus: [], url: "" } unless p.activity.academy?

    {
      prevus: p.header.upcoming_emails.map do |e|
        { genre: e.kind.to_s, libelle: I18n.t("academio.session.auto_emails.kinds.#{e.kind}"), date: e.date.iso8601 }
      end,
      url: "/app/academy/sessions/#{p.list.id}/emails"
    }
  end

  # Le projet d'un outil Participants hors session (null pour une session Academy).
  def self.outil(page)
    a = page.activity
    return nil if a.academy?

    { projet: { id: a.id, nom: a.name }, titre: page.list.title.presence || I18n.t("academio.participants_title") }
  end

  # Un projet qui n'est pas une session : rien de ce que l'en-tête d'une session dit (parcours, type, dates, lieu).
  def self.session_sans_parcours(page)
    a = page.activity
    { projet_id: a.id, nom: a.name, parcours: { cle: "", libelle: "" }, type: nil, du: nil, au: nil, lieu: nil,
      animateurs: [], annulee: false, jour_j: nil, salons: [] }
  end

  def self.session(page)
    h = page.header
    a = page.activity
    type = a.training_type
    today = h.seance_today
    {
      projet_id: a.id,
      nom: a.name,
      parcours: { cle: h.stage.to_s, libelle: I18n.t("academio.stage.#{h.stage}") },
      type: type && { id: type.id, nom: type.name, couleur: type.color.presence, url: AcademyTypesResource.page(type.id) },
      du: a.starts_on&.iso8601,
      au: (a.ends_on || a.starts_on)&.iso8601,
      lieu: a.training_location&.name,
      animateurs: h.facilitators.map(&:display_name),
      annulee: a.academy_cancelled?,
      jour_j: today && "/app/academy/sessions/#{page.list.id}/day-of?seance=#{today.id}",
      salons: salons(a)
    }
  end

  # Le salon de discussion de la session (demande de la coordination Academy) :
  # ses canaux de la Messagerie, seulement si je peux lire le projet (sinon le
  # canal refuserait) et si le hub offre le Chat.
  def self.salons(projet)
    return [] unless Current.user && Tool.hub_offers?("campfire", projet.hub)
    return [] unless Project.accessible_to(Current.user, projet.hub).exists?(projet.id)

    projet.salons.select(&:enabled).map do |t|
      { nom: t.root_recording.title.presence || t.display_name, url: "/app/messaging/channel/#{t.root_recording.id}" }
    end
  end

  # Les onglets de l'en-tête v1 (`_session_header`), dans son ordre.
  # « Aperçu », « Inscrit·es », « Workflow », « Présences », « Documents » et « E-mails » sont en React ; les autres ouvrent l'écran v1.
  def self.onglets(page, _lecture)
    l = page.list
    h = page.header
    o = [
      onglet(:overview, I18n.t("academio.session.tabs.overview"), "/app/academy/sessions/#{l.id}/overview"),
      onglet(:program, I18n.t("session_program.tab"), "/app/academy/sessions/#{l.id}/program"),
      onglet(:inscrits, I18n.t("academio.session.tabs.inscrits"), "/app/academy/sessions/#{l.id}"),
      onglet(:tasks, I18n.t("academio.session.tabs.tasks"), "/app/academy/sessions/#{l.id}/tasks", compte: h.open_tasks_count),
      onglet(:workflow, I18n.t("academio.workflow.session.tab"), "/app/academy/sessions/#{l.id}/workflow"),
      onglet(:attendance, I18n.t("training.attendance.link"), "/app/academy/sessions/#{l.id}/attendance"),
      onglet(:feedbacks, I18n.t("training.feedbacks.link"), "/app/academy/sessions/#{l.id}/feedback"),
      onglet(:documents, I18n.t("training.documents.link"), "/app/academy/sessions/#{l.id}/documents", compte: h.documents_count),
      onglet(:emails, I18n.t("training.emails.link"), "/app/academy/sessions/#{l.id}/emails", compte: h.emails_count)
    ]
    answers = h.answers_count
    o << onglet(:answers, I18n.t("training.answers.link"), "/app/academy/sessions/#{l.id}/answers", compte: answers) if answers
    o << onglet(:budget, I18n.t("session_budget.tab"), "/app/academy/sessions/#{l.id}/budget")
    o << onglet(:finances, I18n.t("training.finances.link"), "/app/academy/sessions/#{l.id}/finances", solde_cents: h.finances.net_cents)
    o
  end

  def self.onglet(cle, libelle, url, compte: nil, solde_cents: nil)
    { cle: cle.to_s, libelle: libelle, url: url, compte: compte, solde_cents: solde_cents }
  end

  def self.lignes(page, recs)
    multiples = page.tarifs_multiples?
    academy = page.activity.academy?
    recs.map { |r| ligne(r, multiples, academy: academy) }
  end

  # Une ligne du bureau des inscriptions v1 (`_participant_row`) : qui, où en est
  # l'inscription, où en est l'argent.
  def self.ligne(rec, tarif_visible, academy: true)
    pa = rec.recordable
    contact = pa.contact
    etat = etat_paiement(pa)
    {
      id: rec.id,
      participant_id: pa.id,
      nom: contact.display_name,
      fiche: fiche(rec, academy),
      statut: pa.status,
      statut_libelle: I18n.t("academio.participant_status.#{pa.status}", default: pa.status.to_s),
      email: contact.email.presence,
      telephone: contact.phone.presence,
      covoiturage: pa.carpooling? ? { cle: pa.carpooling, libelle: I18n.t("academio.carpooling.#{pa.carpooling}", default: pa.carpooling), depart: pa.departure.presence } : nil,
      photos: pa.photo_consent ? true : false,
      # Refused on the public form. Someone registered by hand was never asked.
      photo_refused: pa.source == "form" && !pa.photo_consent,
      tarif: tarif_visible ? pa.participant_category&.label.presence : nil,
      promo: pa.promo_code && { code: pa.promo_code.code, remise_cents: pa.discount_cents.to_i, avant_cents: pa.gross_expected_cents },
      question: pa.registration_answer.present? ? pa.registration_question : nil,
      reponse: pa.registration_answer.presence,
      paiement: {
        etat: etat.to_s,
        libelle: etat == :free ? nil : libelle_paiement(pa, etat),
        attente_jours: pa.awaiting_deposit? ? pa.awaiting_deposit_days : nil,
        place_liberee: pa.awaiting_deposit? && !pa.seat_held?,
        echeance_en_retard: pa.payment_plan&.overdue? ? true : false,
        paye_cents: pa.paid_cents,
        du_cents: pa.expected_cents,
        lien_ouvert: lien_ouvert(pa),
        # How the last payment came in, or the method chosen on the public form
        # while nothing has been received (`received_on` is then null).
        method: payment_method(pa),
        trop_percu_cents: trop_percu_cents(pa, etat)
      },
      echeancier: echeancier(pa.payment_plan)
    }
  end

  # La fiche React de l'inscription : celle de la session Academy, ou celle de l'outil Participants d'un autre projet.
  def self.fiche(rec, academy)
    return "/app/academy/sessions/#{rec.parent_id}/registrations/#{rec.id}" if academy

    "/app/projects/#{rec.bucket_id}/participants/#{rec.parent_id}/registrations/#{rec.id}"
  end

  # Le lien de paiement encore payable hors échéancier (`Payment#cancel!` le
  # retire) : un encaissement saisi à la main pendant qu'il est ouvert ferait
  # payer deux fois si la personne le règle aussi. Les échéances gardent les leurs.
  def self.lien_ouvert(pa)
    des_echeances = pa.payment_plan ? pa.payment_plan.payment_installments.filter_map(&:payment_id) : []
    pay = pa.payments.select { |p| p.payable? && !des_echeances.include?(p.id) }.max_by(&:created_at)
    pay && { id: pay.id, montant_cents: pay.amount_cents }
  end

  # Ce qui a été encaissé au-delà du dû, à rembourser : typiquement un lien
  # annulé que la personne a payé quand même (le webhook l'encaisse, l'argent
  # reçu ne se perd jamais). Nul quand rien ne dépasse ; une inscription
  # annulée a déjà son état « à rembourser » (`refund_due`).
  def self.trop_percu_cents(pa, etat)
    return 0 unless etat == :settled

    [ pa.paid_cents - pa.expected_cents, 0 ].max
  end

  # Read in memory (`payments` is preloaded): one icon per line of the list.
  def self.payment_method(pa)
    last = pa.payments.select { |p| p.paid? || p.refunded? }.max_by { |p| [ p.paid_at || p.created_at, p.id ] }
    # Nothing received yet: the method of the last Checkout opened, else the one of the form.
    opened = pa.payments.select { |p| p.status == "pending" && p.payment_method }.max_by(&:id) unless last
    key = last ? last.method_key : opened&.payment_method || pa.form_data.to_h["payment_method"].to_s.presence
    return nil unless key && I18n.exists?("academio.payment_methods.#{key}")

    { key: key, label: I18n.t("academio.payment_methods.#{key}"), received_on: last && (last.paid_at || last.created_at).to_date.iso8601 }
  end

  # La règle de `AcademioHelper#participant_payment_state`, dans le même ordre.
  def self.etat_paiement(pa)
    expected = pa.expected_cents
    paid = pa.paid_cents
    if (pa.status == "cancelled" || pa.activity_cancelled?) && paid.positive? then :refund_due
    elsif pa.activity_cancelled? then :activity_cancelled
    elsif pa.covered_by_pack? then :covered
    elsif expected.zero? then :free
    elsif paid >= expected then :settled
    elsif paid.positive? then :partial
    else :unpaid
    end
  end

  def self.libelle_paiement(pa, etat)
    return I18n.t("academio.plist.payment_state.#{etat}") unless etat == :covered

    nom = pa.pack_payer_name
    nom.blank? ? I18n.t("academio.plist.payment_state.covered_unnamed") : I18n.t("academio.plist.payment_state.covered", name: nom)
  end

  def self.echeancier(plan)
    return nil unless plan

    {
      echeances: plan.payment_installments.map do |inst|
        etat = inst.state
        {
          id: inst.id,
          libelle: inst.label.presence,
          montant_cents: inst.amount_cents,
          echeance: inst.due_on&.iso8601,
          payee: inst.paid?,
          etat: etat.to_s,
          etat_libelle: etat == :partial ? I18n.t("echeancier.state.partial", amount: ActiveSupport::NumberHelper.number_to_currency(inst.remaining_cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u")) : I18n.t("echeancier.state.#{etat}"),
          # A paid installment that was ticked by hand (not paid through Stripe)
          # can be unticked (`PaymentInstallment#unmarkable?`).
          unmarkable: inst.unmarkable?,
          # Self-service plans: where the automatic debit of this installment
          # stands (processing | failed | succeeded, null before any attempt).
          prelevement: plan.auto_debit? && inst.debit_status.present? ? {
            etat: inst.debit_status,
            libelle: I18n.t("echeancier.debit_state.#{inst.debit_status}", count: inst.debit_attempts),
            motif: inst.debit_status == "failed" ? inst.debit_failure_reason.presence : nil
          } : nil
        }
      end,
      reste_cents: [ plan.outstanding_cents, 0 ].max,
      total_cents: plan.total_cents,
      retard: Academio::InstallmentFollowUp.summary(plan),
      self_service: plan.self_service?,
      prelevement_auto: plan.auto_debit? ? { moyen: plan.payment_method_label.presence } : nil
    }
  end
end
