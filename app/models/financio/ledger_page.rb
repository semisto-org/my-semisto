# v2 (F3) : « Recettes et dépenses » (`/app/finances/ledger`), jumeau de
# l'écran v1 `financio/ledger` (ISC-1524 → ISC-1526, ISC-1528) : la période,
# les trois totaux comparés à la même période de l'an d'avant, « pour 100 € »,
# les catégories (10 au plus, chacune ouvrant ses pièces), la part non classée,
# et les prestations à côté des heures, par personne. Chaque montant calculé
# porte son détail.
module Financio
  class LedgerPage < Screen
    L = "financio.ledger.show".freeze
    TOP_LINES = 10

    def initialize(period: nil, **options)
      super(**options)
      @ledger = Financio::Ledger.new(scope, period: period)
      @coverage = Financio::Coverage.new(scope, @ledger.range)
    end

    def as_json(*)
      json = { frame: frame_json, title: t("#{L}.title"), subtitle: t("#{L}.subtitle"), periods: periods_json(@ledger.period) }
      return json if scope.empty?

      json.merge(totals: totals_json, hundred: %i[revenues expenses].map { hundred_json(_1) },
                 lines: %i[revenues expenses].map { lines_json(_1) }, team: team_json)
    end

    private

    def previous_label
      t("#{L}.previous", from: l(@ledger.previous_range.first, format: :short), to: l(@ledger.previous_range.last, format: :short))
    end

    def signed_percent(delta) = "#{delta.positive? ? "+" : (delta.negative? ? "−" : "")}#{delta.abs} %"

    def totals_json
      totals = [ [ :revenues, @ledger.revenues_cents, @ledger.previous_revenues_cents ],
                 [ :expenses, @ledger.expenses_cents, @ledger.previous_expenses_cents ] ].map do |key, now, before|
        delta = before.positive? ? ((now - before) * 100.0 / before).round : nil
        { key: key.to_s, label: t("#{L}.#{key}"), value: eur(now), negative: false,
          sub: delta ? t("#{L}.delta", delta: signed_percent(delta), previous: eur(before), label: previous_label) : t("#{L}.no_previous"),
          calculation: calculation_json(calculations.ledger_total_calculation(@ledger, key)) }
      end
      result = @ledger.result_cents
      totals << { key: "result", label: t("#{L}.result"), value: eur(result, signed: true), negative: result.negative?,
                  sub: t("#{L}.result_previous", previous: eur(@ledger.previous_result_cents, signed: true), label: previous_label),
                  calculation: calculation_json(calculations.ledger_result_calculation(@ledger)) }
    end

    def hundred_json(kind)
      { key: kind.to_s, title: t("#{L}.hundred.#{kind}"), empty: t("financio.common.no_data"),
        parts: @ledger.hundred(kind).map { |line, share| { label: financio_category_label(line.category), share: share, unclassified: line.unclassified? } } }
    end

    def lines_json(kind)
      lines = kind == :revenues ? @ledger.revenue_lines : @ledger.expense_lines
      max = [ lines.map { [ _1.cents, _1.previous_cents ].max }.max.to_i, 1 ].max
      uncovered = kind == :revenues ? @coverage.revenues_without_category_ratio : @coverage.expenses_without_category_ratio
      { key: kind.to_s, title: t("#{L}.lines.#{kind}"), previous: t("#{L}.lines.previous"),
        all_records: t("#{L}.lines.all_pieces").delete_suffix(" →"), all_records_url: records_url(kind),
        coverage: (t("financio.coverage.#{kind}_without_category", percent: financio_percent(uncovered)) if uncovered && uncovered >= 0.01),
        items: lines.first(TOP_LINES).map { |line| category_json(kind, line, max) } }
    end

    def category_json(kind, line, max)
      delta = line.previous_cents.positive? ? ((line.cents - line.previous_cents) * 100.0 / line.previous_cents).round : nil
      up_good = kind == :revenues
      { label: financio_category_label(line.category), unclassified: line.unclassified?,
        url: records_url(kind, category: line.unclassified? ? "none" : line.category),
        delta: delta && signed_percent(delta), delta_tone: delta && (delta.zero? ? "neutral" : ((delta.positive? == up_good) ? "good" : "bad")),
        value: eur(line.cents), calculation: (calculation_json(calculations.category_calculation(@ledger, kind, line)) if line.cents.positive?),
        bar: (line.cents * 100.0 / max).round(1), previous_bar: (line.previous_cents * 100.0 / max).round(1) }
    end

    def team_json
      { title: t("#{L}.team.title"), hint: t("#{L}.team.hint"), empty: t("financio.common.no_data"),
        columns: %w[person paid billable semos].index_with { t("#{L}.team.#{_1}") }, not_member: t("#{L}.team.not_member"),
        rows: @ledger.team.map do |person|
          { name: person.name, member: person.user.present?,
            paid: person.paid_cents.positive? ? eur(person.paid_cents) : "–",
            paid_calculation: (calculation_json(calculations.person_calculation(person)) if person.paid_cents.positive?),
            billable: person.billable_hours ? financio_hours(person.billable_hours) : "–",
            semos: person.semos_hours ? financio_hours(person.semos_hours) : "–" }
        end }
    end

    def records_url(kind, **filters)
      "/app/finances/records?#{{ structure_id: structure_param, kind: kind, period: @ledger.period }.merge(filters).to_query}"
    end
  end
end
