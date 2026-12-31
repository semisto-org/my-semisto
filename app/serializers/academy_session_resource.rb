# v2 : la page d'une session, onglet « Inscrit·es » (`GET /api/v1/my/academy/sessions/:id`),
# sérialisée depuis `Academio::PageSession`. Les libellés viennent de la v1
# (i18n) et sortent traduits ; les liens mènent aux écrans v1 tant que leur
# version React n'existe pas (les autres onglets, les réglages).
#
# `reading` dit que la personne ne fait que LIRE la session (projet ouvert au
# hub, pas membre) : l'écran n'offre alors aucun geste, comme la v1.
#
# Le même JSON sert la liste d'un outil Participants posé sur un projet qui n'est PAS
# une session Academy (`GET /api/v1/my/participant_lists/:id`, ancien outil que la v2
# ne sait plus poser) : `tool` y dit le projet, et tout ce qui est propre à une session
# (parcours, type, dates, onglets, prix, lien d'inscription publique, e-mails prévus)
# sort neutre ; les fiches mènent à `/app/projects/:projet/participants/:liste/registrations/:id`.
class AcademySessionResource
  include Alba::Resource

  PATHS = Rails.application.routes.url_helpers

  root_key :academy_session

  attribute(:id) { |p| p.list.id }
  attribute(:reading) { |p| params[:reading] ? true : false }
  attribute(:tool) { |p| self.class.tool(p) }
  attribute(:session) { |p| p.activity.academy? ? self.class.session(p) : self.class.session_without_path(p) }
  attribute(:tabs) { |p| p.activity.academy? ? self.class.tabs(p, params[:reading]) : [] }
  attribute(:settings) { |p| params[:reading] || !p.activity.academy? ? nil : "/app/academy/sessions/#{p.list.id}/settings" }

  attribute :places do |p|
    capacity = p.capacity
    {
      taken: p.places.taken,
      capacity: capacity,
      free: capacity && [ capacity - p.places.occupied, 0 ].max,
      awaiting_deposit: p.places.awaiting
    }
  end

  attribute :price do |p|
    base = p.categories.first&.recordable
    vat = p.activity.vat_rate.to_d
    {
      base_cents: base&.price_cents,
      deposit_cents: base&.deposit_cents.to_i.positive? ? base.deposit_cents : nil,
      vat: vat.positive? ? vat.to_f : nil,
      other_rates: [ p.categories.size - 1, 0 ].max,
      packs: p.packs,
      edit: params[:reading] || !p.activity.academy? ? nil : "/app/academy/sessions/#{p.list.id}/pricing"
    }
  end

  attribute :digest do |p|
    {
      registrations: p.recs.size,
      confirmed: p.groups.fetch("confirmed", []).size,
      to_confirm: p.groups.fetch("registered", []).size,
      waiting_list: p.waiting_list.size,
      collected_cents: p.collected_cents,
      expected_cents: p.expected_cents,
      remainder_cents: p.expected_cents - p.collected_cents,
      partial_remainder: p.partial_remainder,
      remainder_without_payment: p.remainder_without_payment
    }
  end

  attribute(:registrations) { |p| self.class.rows(p, p.registrations) }
  attribute(:to_process) { |p| self.class.rows(p, p.to_process) }
  attribute(:waiting_list) { |p| self.class.rows(p, p.waiting_list) }
  attribute(:canceled) { |p| self.class.rows(p, p.canceled) }
  attribute(:days_to_process) { |_| Participant::STALE_DEPOSIT_DAYS }

  # Ce que les gestes de la page proposent (A2b), avec les libellés de la v1 :
  # les tarifs (id de RECORDING, comme le formulaire v1), les statuts d'une
  # inscription et les genres de paiement. Rien pour qui ne fait que lire.
  attribute :form do |p|
    next nil if params[:reading]

    {
      rates: p.categories.map { |c| { id: c.id, label: c.recordable.label } },
      statuses: Participant::STATUSES.map { |st| { key: st, label: I18n.t("academio.participant_status.#{st}") } },
      payment_kinds: Payment::KINDS.map { |k| { key: k, label: I18n.t("academio.payments.kind.#{k}") } },
      payment_methods: Payment::ENTRY_METHODS.map { |m| { key: m, label: I18n.t("academio.payment_methods.#{m}") } },
      # The automatic reminders of a payment plan, as the v1 hint says them.
      plan_reminder_days: { before: PaymentInstallment::UPCOMING_LEAD_DAYS, after: PaymentInstallment::OVERDUE_LAG_DAYS },
      # La boîte Academy en copie de l'échéancier et de ses rappels (`AcademyMailer::ACADEMY_INBOX`).
      plan_cc_email: AcademyMailer::ACADEMY_INBOX
    }
  end

  attribute :public_registration do |p|
    # Un outil Participants hors session n'a ni mode ni lien d'inscription publique : rien n'est lu, rien n'est écrit
    # (`registration_list` pose son jeton à la demande).
    next { mode: "", mode_label: "", link: nil, preview: nil } unless p.activity.academy?

    list = p.registration_list
    open = list.registration_open?
    # The setting can stay « open » after the sessions are over, or after a
    # cancellation. The badge and the link follow what the public form accepts.
    mode = p.activity.registration_mode.to_s
    if mode == "open" && !open
      mode = p.activity.academy_sessions_past? ? "past" : "closed"
    end
    token = open ? list.registration_token.presence : nil
    {
      mode: mode,
      mode_label: mode == "past" ? I18n.t("academio.registration.past_status") : I18n.t("academio.registration_mode.#{mode}", default: mode),
      link: token && "#{params[:base_url]}#{PATHS.public_registration_path(token)}",
      preview: token && PATHS.public_registration_path(token)
    }
  end

  attribute :emails_auto do |p|
    next { planned: [], url: "" } unless p.activity.academy?

    {
      planned: p.header.upcoming_emails.map do |e|
        { kind: e.kind.to_s, label: I18n.t("academio.session.auto_emails.kinds.#{e.kind}"), date: e.date.iso8601 }
      end,
      url: "/app/academy/sessions/#{p.list.id}/emails"
    }
  end

  # Le projet d'un outil Participants hors session (null pour une session Academy).
  def self.tool(page)
    a = page.activity
    return nil if a.academy?

    { project: { id: a.id, name: a.name }, title: page.list.title.presence || I18n.t("academio.participants_title") }
  end

  # Un projet qui n'est pas une session : rien de ce que l'en-tête d'une session dit (parcours, type, dates, lieu).
  def self.session_without_path(page)
    a = page.activity
    { project_id: a.id, name: a.name, track: { key: "", label: "" }, type: nil, from: nil, until: nil, location: nil,
      facilitators: [], canceled: false, day_of: nil, rooms: [] }
  end

  def self.session(page)
    h = page.header
    a = page.activity
    type = a.training_type
    today = h.class_session_today
    {
      project_id: a.id,
      name: a.name,
      track: { key: h.stage.to_s, label: I18n.t("academio.stage.#{h.stage}") },
      type: type && { id: type.id, name: type.name, color: type.color.presence, url: AcademyTypesResource.page(type.id) },
      from: a.starts_on&.iso8601,
      until: (a.ends_on || a.starts_on)&.iso8601,
      location: a.training_location&.name,
      facilitators: h.facilitators.map(&:display_name),
      canceled: a.academy_cancelled?,
      day_of: today && "/app/academy/sessions/#{page.list.id}/day-of?class=#{today.id}",
      rooms: rooms(a)
    }
  end

  # Le salon de discussion de la session (demande de la coordination Academy) :
  # ses canaux de la Messagerie, seulement si je peux lire le projet (sinon le
  # canal refuserait) et si le hub offre le Chat.
  def self.rooms(project)
    return [] unless Current.user && Tool.hub_offers?("campfire", project.hub)
    return [] unless Project.accessible_to(Current.user, project.hub).exists?(project.id)

    project.rooms.select(&:enabled).map do |t|
      { name: t.root_recording.title.presence || t.display_name, url: "/app/messaging/channel/#{t.root_recording.id}" }
    end
  end

  # Les onglets de l'en-tête v1 (`_session_header`), dans son ordre.
  # « Aperçu », « Inscrit·es », « Workflow », « Présences », « Documents » et « E-mails » sont en React ; les autres ouvrent l'écran v1.
  def self.tabs(page, _reading)
    l = page.list
    h = page.header
    o = [
      tab(:overview, I18n.t("academio.session.tabs.overview"), "/app/academy/sessions/#{l.id}/overview"),
      tab(:program, I18n.t("session_program.tab"), "/app/academy/sessions/#{l.id}/program"),
      tab(:inscrits, I18n.t("academio.session.tabs.inscrits"), "/app/academy/sessions/#{l.id}"),
      tab(:tasks, I18n.t("academio.session.tabs.tasks"), "/app/academy/sessions/#{l.id}/tasks", account: h.open_tasks_count),
      tab(:workflow, I18n.t("academio.workflow.session.tab"), "/app/academy/sessions/#{l.id}/workflow"),
      tab(:attendance, I18n.t("training.attendance.link"), "/app/academy/sessions/#{l.id}/attendance"),
      tab(:feedbacks, I18n.t("training.feedbacks.link"), "/app/academy/sessions/#{l.id}/feedback"),
      tab(:documents, I18n.t("training.documents.link"), "/app/academy/sessions/#{l.id}/documents", account: h.documents_count),
      tab(:emails, I18n.t("training.emails.link"), "/app/academy/sessions/#{l.id}/emails", account: h.emails_count)
    ]
    answers = h.answers_count
    o << tab(:answers, I18n.t("training.answers.link"), "/app/academy/sessions/#{l.id}/answers", account: answers) if answers
    o << tab(:budget, I18n.t("session_budget.tab"), "/app/academy/sessions/#{l.id}/budget")
    o << tab(:finances, I18n.t("training.finances.link"), "/app/academy/sessions/#{l.id}/finances", balance_cents: h.finances.net_cents)
    o
  end

  def self.tab(key, label, url, account: nil, balance_cents: nil)
    { key: key.to_s, label: label, url: url, account: account, balance_cents: balance_cents }
  end

  def self.rows(page, recs)
    multiples = page.multiple_rates?
    academy = page.activity.academy?
    recs.map { |r| row(r, multiples, academy: academy) }
  end

  # Une ligne du bureau des inscriptions v1 (`_participant_row`) : qui, où en est
  # l'inscription, où en est l'argent.
  def self.row(rec, visible_rate, academy: true)
    pa = rec.recordable
    contact = pa.contact
    state = payment_state(pa)
    {
      id: rec.id,
      participant_id: pa.id,
      name: contact.display_name,
      record_sheet: record_sheet(rec, academy),
      status: pa.status,
      status_label: I18n.t("academio.participant_status.#{pa.status}", default: pa.status.to_s),
      email: contact.email.presence,
      phone: contact.phone.presence,
      carpool: pa.carpooling? ? { key: pa.carpooling, label: I18n.t("academio.carpooling.#{pa.carpooling}", default: pa.carpooling), departure: pa.departure.presence } : nil,
      photos: pa.photo_consent ? true : false,
      # Refused on the public form. Someone registered by hand was never asked.
      photo_refused: pa.source == "form" && !pa.photo_consent,
      rate: visible_rate ? pa.participant_category&.label.presence : nil,
      promo: pa.promo_code && { code: pa.promo_code.code, discount_cents: pa.discount_cents.to_i, before_cents: pa.gross_expected_cents },
      question: pa.registration_answer.present? ? pa.registration_question : nil,
      reply: pa.registration_answer.presence,
      payment: {
        state: state.to_s,
        label: state == :free ? nil : payment_label(pa, state),
        waiting_days: pa.awaiting_deposit? ? pa.awaiting_deposit_days : nil,
        place_released: pa.awaiting_deposit? && !pa.seat_held?,
        overdue_due_date: pa.payment_plan&.overdue? ? true : false,
        paid_cents: pa.paid_cents,
        due_cents: pa.expected_cents,
        open_link: open_link(pa),
        # How the last payment came in, or the method chosen on the public form
        # while nothing has been received (`received_on` is then null).
        method: payment_method(pa),
        overpaid_cents: overpaid_cents(pa, state)
      },
      schedule: schedule(pa.payment_plan)
    }
  end

  # La fiche React de l'inscription : celle de la session Academy, ou celle de l'outil Participants d'un autre projet.
  def self.record_sheet(rec, academy)
    return "/app/academy/sessions/#{rec.parent_id}/registrations/#{rec.id}" if academy

    "/app/projects/#{rec.bucket_id}/participants/#{rec.parent_id}/registrations/#{rec.id}"
  end

  # Le lien de paiement encore payable hors échéancier (`Payment#cancel!` le
  # retire) : un encaissement saisi à la main pendant qu'il est ouvert ferait
  # payer deux fois si la personne le règle aussi. Les échéances gardent les leurs.
  def self.open_link(pa)
    due_dates = pa.payment_plan ? pa.payment_plan.payment_installments.filter_map(&:payment_id) : []
    pay = pa.payments.select { |p| p.payable? && !due_dates.include?(p.id) }.max_by(&:created_at)
    pay && { id: pay.id, amount_cents: pay.amount_cents }
  end

  # Ce qui a été encaissé au-delà du dû, à rembourser : typiquement un lien
  # annulé que la personne a payé quand même (le webhook l'encaisse, l'argent
  # reçu ne se perd jamais). Nul quand rien ne dépasse ; une inscription
  # annulée a déjà son état « à rembourser » (`refund_due`).
  def self.overpaid_cents(pa, state)
    return 0 unless state == :settled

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
  def self.payment_state(pa)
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

  def self.payment_label(pa, state)
    return I18n.t("academio.plist.payment_state.#{state}") unless state == :covered

    name = pa.pack_payer_name
    name.blank? ? I18n.t("academio.plist.payment_state.covered_unnamed") : I18n.t("academio.plist.payment_state.covered", name: name)
  end

  def self.schedule(plan)
    return nil unless plan

    {
      due_dates: plan.payment_installments.map do |inst|
        state = inst.state
        {
          id: inst.id,
          label: inst.label.presence,
          amount_cents: inst.amount_cents,
          due_date: inst.due_on&.iso8601,
          paid: inst.paid?,
          state: state.to_s,
          state_label: state == :partial ? I18n.t("echeancier.state.partial", amount: ActiveSupport::NumberHelper.number_to_currency(inst.remaining_cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u")) : I18n.t("echeancier.state.#{state}"),
          # A paid installment that was ticked by hand (not paid through Stripe)
          # can be unticked (`PaymentInstallment#unmarkable?`).
          unmarkable: inst.unmarkable?,
          # Self-service plans: where the automatic debit of this installment
          # stands (processing | failed | succeeded, null before any attempt).
          direct_debit: plan.auto_debit? && inst.debit_status.present? ? {
            state: inst.debit_status,
            label: I18n.t("echeancier.debit_state.#{inst.debit_status}", count: inst.debit_attempts),
            reason: inst.debit_status == "failed" ? inst.debit_failure_reason.presence : nil
          } : nil
        }
      end,
      remainder_cents: [ plan.outstanding_cents, 0 ].max,
      total_cents: plan.total_cents,
      delay: Academio::InstallmentFollowUp.summary(plan),
      self_service: plan.self_service?,
      auto_direct_debit: plan.auto_debit? ? { payment_method: plan.payment_method_label.presence } : nil
    }
  end
end
