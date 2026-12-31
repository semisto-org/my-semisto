# « Chiffres », the first screen (`/app/finances`, mock-up of 2026-12-30): the
# answer in one line, four figures, revenues and expenses month by month with the
# three projected ones, the pôles, what there is to decide and where the team's
# time goes. A past fiscal year (`year`) shows its own result, months and pôles;
# what we have today stays today's. The board sheet (`Financio::BoardSheetPdf`)
# prints the same page, so the two can never disagree.
module Financio
  class OverviewPage < Screen
    H = "financio.home.show".freeze
    BUDGET_SEASON = 10..12 # the draft of next year's budget is worth a look from October
    TICKS = 4

    attr_reader :year

    def initialize(year: nil, **options)
      super(**options)
      @today = scope.today
      @year = year.to_i
      @year = @today.year unless years.include?(@year)
      # `year_to_date` of a year seen from its last day is the whole year.
      @year_scope = past? ? Financio::Scope.new(hub: hub, structure: structure, today: Date.new(@year, 12, 31)) : scope
    end

    def past? = @year != @today.year

    # The years that hold a document, this one always offered.
    def years
      @years ||= begin
        found = scope.revenues.distinct.pluck(Arel.sql("EXTRACT(YEAR FROM #{Scope::REVENUE_DATE})::int")) +
                scope.expenses.distinct.pluck(Arel.sql("EXTRACT(YEAR FROM #{Scope::EXPENSE_DATE})::int"))
        (found.select { _1 < @today.year } + [ @today.year ]).uniq.sort.reverse
      end
    end

    def as_json(*)
      json = { frame: frame_json, title: t("#{H}.title"), subtitle: subtitle, year: year, years: years }
      return json if scope.empty?

      json.merge(verdict: verdict_json, kpis: kpis_json, months: months_json, poles: poles_json, decide: past? ? [] : decide_json,
                 time: (time_json unless past?),
                 board_sheet_url: financio_board_sheet_path({ structure_id: structure_param, year: (year if past?) }.compact))
    end

    private

    def treasury = @treasury ||= Financio::Treasury.new(scope, freshness: freshness)
    def overview = @overview ||= Financio::Overview.new(@year_scope)
    def poles = @poles ||= Financio::Poles.new(@year_scope)

    def subtitle
      past? ? t("#{H}.subtitle_past", year: year) : t("#{H}.subtitle", date: l(@today, format: :long))
    end

    def verdict_json
      verdict = treasury.verdict
      { key: verdict.to_s, title: t("#{H}.verdict.#{verdict}.title"), text: verdict_text(verdict),
        consolidated: (t("#{H}.consolidated") if structure.nil? && structures.size > 1) }
    end

    def verdict_text(verdict)
      return t("#{H}.verdict.unknown.text") if verdict == :unknown

      months = financio_decimal(treasury.autonomy_months)
      below = treasury.projection.find { _1.end_cents < treasury.safety_threshold_cents }
      if verdict == :tight then t("#{H}.verdict.below_now", months: months, safety: safety)
      elsif below then t("#{H}.verdict.projection_below", months: months, month: l(below.month, format: "%B"))
      else t("#{H}.verdict.above", months: months, month: l(treasury.projection.last.month, format: "%B"))
      end
    end

    def safety = financio_decimal(treasury.safety_months, digits: (treasury.safety_months.to_f % 1).zero? ? 0 : 1)

    def kpis_json
      autonomy = treasury.autonomy_months
      result = overview.result_cents
      late = treasury.late_receivables
      {
        available: { label: t("#{H}.kpi.available"), value: eur(treasury.available_cents), sub: t("#{H}.kpi.available_sub"),
                     calculation: calculation_json(calculations.available_calculation(treasury)) },
        autonomy: { label: t("#{H}.kpi.autonomy"), value: autonomy ? t("#{H}.kpi.months", n: financio_decimal(autonomy)) : "–",
                    sub: t("#{H}.kpi.autonomy_sub", safety: safety), calculation: (calculation_json(calculations.autonomy_calculation(treasury)) if autonomy) },
        result: { label: t("#{H}.kpi.result", year: year), value: eur(result, signed: true), negative: result.negative?,
                  sub: t("#{H}.kpi.result_sub", revenues: eur(overview.revenues_cents), expenses: eur(overview.expenses_cents)),
                  calculation: calculation_result_json },
        to_collect: { label: t("#{H}.kpi.to_collect"), value: eur(treasury.receivables_cents), late: late.any?,
                      sub: late.any? ? t("#{H}.kpi.late", amount: eur(late.sum(&:amount_cents))) : t("#{H}.kpi.no_late"),
                      calculation: calculation_json(calculations.outstanding_calculation(treasury, :receivables)) }
      }
    end

    # The ledger only opens on this year and the last one: an older result has no link.
    def calculation_result_json
      json = calculation_json(calculations.result_calculation(overview))
      return json unless past?

      url = "#{V2[:ledger]}?#{{ structure_id: structure_param, period: "last_year" }.to_query}"
      json.merge(links: year == @today.year - 1 ? json[:links].map { _1.merge(url: url) } : [])
    end

    # Heights in percent of the scale. The three coming months are those of the
    # treasury projection, hence VAT included: the note under the chart says so.
    def months_json
      real = overview.bars.map { [ _1.month, _1.revenues_cents, _1.expenses_cents, false ] }
      projected = past? ? [] : treasury.projection.map { |m| [ m.month, m.receivables_cents + m.habitual_cents, m.payables_cents + m.planned_cents + m.running_cents, true ] }
      rows = real + projected
      ticks = scale(rows.map { |row| row[1, 2].max }.max)
      percent = ->(cents) { cents.positive? ? [ cents * 100.0 / ticks.last, 0.5 ].max.round(1) : 0 }
      { title: t("#{H}.bars.title"), revenues: t("#{H}.bars.revenues"), expenses: t("#{H}.bars.expenses"),
        projected: (t("#{H}.bars.projected") if projected.any?), note: (t("#{H}.bars.note") if projected.any?),
        ticks: ticks.map { { label: tick_label(_1), percent: (_1 * 100.0 / ticks.last).round(1) } },
        items: rows.map do |month, revenues, expenses, ahead|
          { letter: l(month, format: "%B").first.upcase, projected: ahead, revenues: percent.(revenues), expenses: percent.(expenses),
            tip: t("#{H}.bars.#{ahead ? "tip_projected" : "tip"}", month: financio_month(month, format: :long), revenues: eur(revenues), expenses: eur(expenses)) }
        end }
    end

    # Round steps (1, 2, 2.5 or 5 times a power of ten) from zero to above the highest bar.
    def scale(max)
      raw = [ max.to_i, 100_00 ].max / TICKS.to_f
      power = 10**Math.log10(raw).floor
      step = ([ 1, 2, 2.5, 5, 10 ].find { _1 * power >= raw } * power).round
      (0..(max.to_f / step).ceil.clamp(1, TICKS)).map { _1 * step }
    end

    def tick_label(cents)
      euros = cents / 100
      return "0" if euros.zero?

      euros >= 1000 ? "#{financio_decimal(euros / 1000.0, digits: (euros % 1000).zero? ? 0 : 1)} k" : euros.to_s
    end

    # Every pôle with its share, then what has none: the results add up to the year's.
    def poles_json
      rows = poles.cards.reject { _1.revenues_cents.zero? && _1.direct_expenses_cents.zero? }.map do |card|
        pole_row(card.pole.label, financio_pole_hex(card.pole), card.revenues_cents, card.direct_expenses_cents)
      end
      outside = [ poles.revenues_without_pole_cents, poles.common_expenses_cents ]
      rows << pole_row(t("#{H}.poles.none"), nil, *outside) if outside.any?(&:positive?)
      return nil if rows.empty?

      { title: t("#{H}.poles.title"), columns: %w[pole revenues expenses result].index_with { t("#{H}.poles.#{_1}") }, rows: rows }
    end

    def pole_row(label, color, revenues, expenses)
      { label: label, color: color, revenues: eur(revenues), expenses: eur(expenses), result: eur(revenues - expenses, signed: true), negative: revenues < expenses }
    end

    # What waits for someone, each with the screen that shows it.
    def decide_json
      signals = Financio::Signals.new(scope, treasury: treasury)
      late = signals.late_receivables&.params
      quotes = signals.pending_quotes&.params
      documents = signals.missing_documents&.params
      without_pole = poles.common_expenses.count
      [
        (decide_item(:late, v2(:treasury), count: late[:count], amount: eur(late[:amount_cents])) if late),
        (decide_item(:quotes, v2(:decide), count: quotes[:count], amount: eur(quotes[:amount_cents])) if quotes),
        (decide_item(:documents, v2(:records, kind: "expenses"), count: documents[:count]) if documents),
        (decide_item(:without_pole, v2(:records, kind: "expenses", pole: "none"), count: without_pole) if without_pole.positive?),
        (decide_item(:budget, v2(:unit_costs), count: 1, year: @today.year + 1, from: @today.year) if BUDGET_SEASON.cover?(@today.month))
      ].compact
    end

    def decide_item(key, url, **options)
      { key: key.to_s, title: t("#{H}.decide.#{key}.title", **options), detail: t("#{H}.decide.#{key}.detail", **options), url: url }
    end

    def v2(key, **filters) = "#{V2.fetch(key)}?#{{ structure_id: structure_param, **filters }.to_query}"

    # The hours of the last month that has some, this one or the one before.
    def time_json
      month = [ @today.beginning_of_month, @today.beginning_of_month << 1 ].find { scope.timesheets.where(worked_on: _1.._1.end_of_month).sum(:hours).positive? }
      return nil unless month

      range = month..month.end_of_month
      rows = Financio::Poles.new(scope, range: range).cards.map { [ _1.pole.label, _1.hours ] }.select { _2.positive? }.sort_by { -_2 }
      others = scope.timesheets.where(worked_on: range).sum(:hours).to_f - rows.sum(&:last)
      rows << [ t("#{H}.time.others"), others ] if others.round(2).positive?
      max = rows.map(&:last).max
      { title: t("#{H}.time.title", month: l(month, format: "%B")).gsub(/\bde (?=[ao])/, "d'"),
        rows: rows.map { |label, hours| { label: label, hours: financio_hours(hours), share: (hours * 100.0 / max).round(1) } } }
    end
  end
end
