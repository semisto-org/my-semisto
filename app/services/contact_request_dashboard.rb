# The figures of the CRM (Michael, 2026-12-24, lot 4): what came in, what was
# won and lost, by month and by pole, why it was lost, and how long people
# waited before someone called. A request counts in the year it came in.
#
# The success rate is read on what is decided (won, lost, without follow-up):
# a request still open is neither a success nor a failure yet. Design Labs
# requests are followed in Terranova and do not appear here.
class ContactRequestDashboard
  def initialize(hub, year:, pole_id: nil)
    @hub = hub
    @year = year
    @pole_id = pole_id.presence
  end

  def years
    first = @hub.contact_requests.minimum(:created_at)&.year || Date.current.year
    (first..Date.current.year).to_a.reverse
  end

  def to_h
    rows = scope.to_a
    {
      year: @year,
      years: years,
      poles: ContactRequest.offered_poles(@hub).map { |p| ContactRequestResource.pole(p) },
      totals: figures(rows).merge(amount_won_cents: rows.select { _1.status == "won" }.sum { _1.amount_cents.to_i }),
      months: (1..12).map { |m| { month: format("%04d-%02d", @year, m) }.merge(counts(rows.select { _1.created_at.month == m })) },
      by_pole: by_pole(rows),
      origins: rows.group_by(&:origin).map { |o, rs| { value: o, label: I18n.t("contact_requests.origins.#{o}"), count: rs.size } }.sort_by { [ -_1[:count], _1[:label] ] },
      loss_reasons: loss_reasons(rows)
    }
  end

  private

  def scope
    s = @hub.contact_requests.includes(:pole).where(created_at: Date.new(@year).all_year)
    @pole_id ? s.where(pole_id: @pole_id) : s
  end

  def counts(rows)
    by = rows.group_by(&:status).transform_values(&:size)
    { received: rows.size, won: by["won"].to_i, lost: by["lost"].to_i, dropped: by["dropped"].to_i, open: ContactRequest::OPEN.sum { by[_1].to_i } }
  end

  def figures(rows)
    c = counts(rows)
    decided = c[:won] + c[:lost] + c[:dropped]
    days = rows.filter_map(&:days_to_first_contact).sort
    c.merge(
      won_rate: decided.zero? ? nil : (100.0 * c[:won] / decided).round,
      median_days_to_first_contact: median(days),
      waiting_first_contact: rows.count { _1.status == "new" }
    )
  end

  def median(sorted)
    return nil if sorted.empty?

    mid = sorted.size / 2
    sorted.size.odd? ? sorted[mid] : ((sorted[mid - 1] + sorted[mid]) / 2.0).round
  end

  def by_pole(rows)
    rows.group_by(&:pole).map { |pole, rs| { pole: pole && ContactRequestResource.pole(pole) }.merge(figures(rs)) }
        .sort_by { [ -_1[:received], _1[:pole] ? _1[:pole][:label] : "~" ] }
  end

  # Free words: the same reason written alike counts once, without case nor accents.
  def loss_reasons(rows)
    lost = rows.select { %w[lost dropped].include?(_1.status) }
    groups = lost.group_by { _1.status == "dropped" && _1.loss_reason.blank? ? :dropped : I18n.transliterate(_1.loss_reason.to_s).downcase }
    groups.map do |key, rs|
      label = key == :dropped ? I18n.t("contact_requests.dashboard.dropped") : (key.blank? ? I18n.t("contact_requests.dashboard.no_reason") : rs.first.loss_reason)
      { reason: label, count: rs.size }
    end.sort_by { [ -_1[:count], _1[:reason] ] }
  end
end
