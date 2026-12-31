# v2 : une activité Semisto Experience dans l'Espace Membre, ce que rend
# `MySemisto::ExperienceController#show` (`experience/show`) : mes inscrits
# (leurs NOMS seulement, chacun avec son fil relais), la jauge, la rentabilité
# avant le jour J ou mon décompte à partir du jour J (ou de l'annulation), les
# avis anonymes, et l'e-mail groupé avec son historique.
#
# Aucune règle n'est réécrite : les inscrits sont `ExperienceBroadcast.recipients`
# avec leur `ExperienceRelay`, les chiffres sont ceux d'`Experience::Statement`,
# les phrases celles des clés i18n de la v1.
class ExperienceSessionScreen
  H = ApplicationController.helpers

  attr_reader :proposal, :activity, :slot

  def initialize(proposal, today: Date.current)
    @proposal = proposal
    @activity = proposal.project
    @slot = proposal.experience_slot
    @today = today
  end

  # Les inscrits vivants, par leur nom, avec leur fil relais (`load_registrants`).
  def registrants
    @registrants ||= ExperienceBroadcast.recipients(activity)
                                        .filter_map { |p| (relay = ExperienceRelay.for_participant(p)) && [ p.contact&.civil_name.to_s, relay ] }
                                        .sort_by { |name, _| name.downcase }
  end

  def as_json(*)
    {
      id: activity.id,
      name: activity.name,
      subtitle: [ ExperienceSpaceScreen.date_line(slot), slot.training_location&.name ].compact.join(" · "),
      cancelled_notice: proposal.cancelled? ? t("cancelled_notice", date: I18n.l(proposal.cancelled_at.to_date, format: :long)) : nil,
      registrants: registrants_json,
      after: {
        title: t("after.title"), body: t("after.body"),
        links: [
          { key: "attendance", label: t("attendance.title"), href: "/app/member/experience/#{activity.id}/attendance" },
          { key: "expenses", label: t("expenses.title"), href: "/app/member/experience/#{activity.id}/expenses" }
        ]
      },
      documents: { title: t("documents.title"), body: t("documents.body"), label: t("documents.open"), href: "/app/member/trainer/#{activity.id}" },
      profitability: profitability,
      statement: statement_json,
      feedbacks: feedbacks_json,
      email: email_json
    }
  end

  private

  def t(key, **) = I18n.t("my_semisto.experience.#{key}", **)
  def eur(cents) = H.eur_cents(cents)

  def registrants_json
    ids = registrants.map { |_, r| r.id }
    counts = ExperienceMessage.where(experience_relay_id: ids).group(:experience_relay_id).count
    last_inbound = ExperienceMessage.where(experience_relay_id: ids, direction: "to_trainer").group(:experience_relay_id).maximum(:created_at)
    missing = proposal.min_participants.to_i - registrants.size
    {
      title: t("registrants.title"),
      gauge: t("registered", count: registrants.size, min: proposal.min_participants, max: proposal.max_participants),
      below_min: missing.positive? && !proposal.cancelled? ? t("registrants.below_min", count: missing) : nil,
      people: registrants.map do |name, relay|
        count = counts[relay.id].to_i
        at = last_inbound[relay.id]
        {
          relay_id: relay.id, name: name,
          messages: count.positive? ? t("registrants.messages", count: count) : nil,
          replied: at ? t("registrants.replied", date: I18n.l(at, format: :short)) : nil,
          write: t("registrants.write"),
          href: "/app/member/experience/#{activity.id}/messages/#{relay.id}"
        }
      end,
      none: t("registrants.none"),
      privacy: t("registrants.privacy")
    }
  end

  def statement = @statement ||= Experience::Statement.new(proposal)

  # Le décompte, visible dès le jour de l'activité ou dès l'annulation ; avant,
  # la rentabilité selon le nombre d'inscrits.
  def statement_due? = slot.date <= @today || proposal.cancelled?

  def profitability
    return nil if statement_due? || proposal.cancelled?

    {
      title: t("profitability.title"),
      hint: t("profitability.hint", price: eur(proposal.price_cents)),
      headers: { revenue: t("profitability.revenue"), costs: t("profitability.costs"), share: t("profitability.share") },
      rows: statement.projections(registrants.size).map do |key, p|
        { key: key.to_s, label: t("profitability.rows.#{key}", count: p.count), revenue: eur(p.revenue_cents), costs: eur(-p.costs_cents), share: eur(p.trainer_cents) }
      end,
      note: t("profitability.note")
    }
  end

  def statement_json
    return nil unless statement_due?

    s = statement
    base = { title: t("statement.title"), status: t("statement.#{s.closed? ? 'closed' : 'open'}") }
    return base.merge(no_rule: I18n.t("experience_statement.no_rule"), figures: nil) unless s.rule

    figures = [
      [ :revenue, s.revenue_cents ], [ :reimbursed, -s.reimbursed_cents ], [ :net, s.net_cents ],
      [ :trainer, s.trainer_cents, s.rule.trainer_percent ], [ :pole, s.pole_cents, s.rule.pole_percent ],
      [ :project, s.project_cents, s.rule.project_percent ], [ :invoice, s.invoice_cents ]
    ].map do |key, cents, pct|
      { key: key.to_s, label: I18n.t("experience_statement.rows.#{key}", rate: pct, pot: s.pot_project&.name || I18n.t("experience_statement.no_pot")), amount: eur(cents) }
    end
    footnote = if s.cancelled? then I18n.t("experience_statement.cancelled")
    elsif s.uncovered_expenses_cents.positive? then I18n.t("experience_statement.uncovered", amount: eur(s.uncovered_expenses_cents))
    end

    base.merge(no_rule: nil, figures: figures, footnote: footnote, invoice: invoice_json(s))
  end

  def invoice_json(s)
    if proposal.volunteer?
      return { key: "volunteer", title: t("statement.volunteer_title", amount: eur(s.invoice_cents)), lines: [ t("statement.volunteer_body") ], hint: nil }
    end

    structure = Structure.default_for(activity.hub)
    lines = [ t("statement.invoice_from", name: proposal.billing_name, number: proposal.billing_number) ]
    if structure
      lines << ([ t("statement.invoice_to"), structure.name, structure.address.presence,
                  (t("statement.enterprise", number: structure.enterprise_number) if structure.enterprise_number.present?) ].compact.join("\n"))
    end
    { key: "invoice", title: t("statement.invoice_title", amount: eur(s.invoice_cents)), lines: lines, hint: t("statement.invoice_hint") }
  end

  # Les avis des participant·es, sans leur nom (2026-10-19).
  def feedbacks_json
    feedbacks = SessionFeedback.joins(:recording).merge(Recording.active)
                               .where(recordings: { bucket_id: activity.id }).order(created_at: :desc).to_a
    return nil if feedbacks.empty?

    {
      title: t("feedbacks.title"),
      summary: t("feedbacks.summary", count: feedbacks.size,
                                      average: H.number_with_precision(feedbacks.sum(&:rating).to_f / feedbacks.size, precision: 1),
                                      recommend: (feedbacks.count(&:would_recommend) * 100.0 / feedbacks.size).round),
      max: SessionFeedback::RATING_RANGE.max,
      items: feedbacks.map { |fb| { id: fb.id, rating: fb.rating, comment: fb.comment.presence } },
      privacy: t("feedbacks.privacy")
    }
  end

  def email_json
    count = registrants.size
    {
      title: t("email.title"), hint: t("email.hint"),
      subject_label: t("email.subject"), body_label: t("email.body"),
      send_label: count.positive? ? t("email.send", count: count) : t("email.send_nobody"),
      confirm: t("email.confirm"),
      can_send: count.positive?,
      history_title: t("email.history"),
      history: activity.experience_broadcasts.recent_first.limit(20).map do |b|
        { id: b.id, subject: b.subject, meta: "#{I18n.l(b.created_at, format: :short)} · #{t('email.recipients', count: b.recipients_count)}", body: b.body }
      end
    }
  end
end
