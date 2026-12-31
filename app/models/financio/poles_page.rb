# v2 (F4) : « Qui fait vivre quoi » (`/app/finances/poles`), jumeau de l'écran
# v1 `financio/poles` (ISC-1529 → ISC-1531) : la cascade des contributions
# jusqu'au résultat (sa géométrie calculée ici, comme la v1 la calcule dans la
# vue), une carte par pôle, les frais communs ligne par ligne (chacun ouvre ses
# pièces), et les pots, nourris par les bilans clôturés de la période
# (`ContributionPots`, les mêmes chiffres que `GET /financio/pots`). Les pots
# se lisent même sans pièce importée, comme en v1.
module Financio
  class PolesPage < Screen
    S = "financio.poles.show".freeze
    CHART_PX = 240

    def initialize(period: nil, **options)
      super(**options)
      @ledger = Financio::Ledger.new(scope, period: period)
      @poles = Financio::Poles.new(scope, range: @ledger.range)
      @pots = ContributionPots.new(hub, range: @ledger.range)
    end

    def as_json(*)
      json = { frame: frame_json, title: t("#{S}.title"), subtitle: t("#{S}.subtitle"), periods: periods_json(@ledger.period), pots: pots_json }
      return json if scope.empty?

      json.merge(waterfall: waterfall_json, cards: @poles.cards.map { card_json(_1) }, common: common_json)
    end

    private

    def period = @ledger.period

    def waterfall_json
      coverage = @poles.coverage
      steps = @poles.steps
      running = 0
      bounds = steps.map { |s| running += s.cents } + [ 0 ]
      top = [ bounds.max, 1 ].max
      bottom = [ bounds.min, 0 ].min
      span = (top - bottom).to_f
      px = ->(v) { ((v - bottom) / span * CHART_PX).round }
      running = 0
      bars = steps.map do |step|
        from = running
        running += step.cents
        lo, hi = [ from, running ].minmax
        { label: step.kind == :pole ? step.label : t("#{S}.waterfall.#{step.kind}"), kind: step.kind.to_s, value: eur(step.cents, signed: true),
          negative: step.cents.negative?, bottom: px.(lo), height: [ px.(hi) - px.(lo), 2 ].max, value_bottom: px.(hi) + 4,
          calculation: calculation_json(calculations.market_calculation(@poles, step, period)) }
      end
      result = @poles.result_cents
      lo, hi = [ result, 0 ].minmax
      bars << { label: t("#{S}.waterfall.result"), kind: "result", value: eur(result, signed: true), negative: result.negative?,
                bottom: px.(lo), height: [ px.(hi) - px.(lo), 2 ].max, value_bottom: px.(hi) + 4,
                calculation: calculation_json(calculations.poles_result_calculation(@poles)) }
      { title: t("#{S}.waterfall.title"), hint: t("#{S}.waterfall.hint"), height: CHART_PX, zero: px.(0),
        coverage: [ coverage_text(coverage.revenues_without_pole_ratio, "revenues_without_pole"),
                    coverage_text(coverage.expenses_without_pole_ratio, "expenses_without_pole") ].compact,
        bars: bars }
    end

    def coverage_text(ratio, key) = (t("financio.coverage.#{key}", percent: financio_percent(ratio)) if ratio && ratio >= 0.01)

    # Un pôle SANS AUCUNE recette rattachée dit « – » et pourquoi (v1, 28/09) :
    # ce n'est pas un pôle qui ne rapporte rien.
    def card_json(card)
      unlinked = card.revenues_cents.zero?
      { id: card.pole.id, label: card.pole.label, unlinked: unlinked, unlinked_text: (t("#{S}.card.unlinked") if unlinked),
        figures: [
          { key: "revenues", label: t("#{S}.card.revenues"), value: unlinked ? "–" : eur(card.revenues_cents),
            calculation: (calculation_json(calculations.pole_revenues_calculation(@poles, card, period)) unless unlinked) },
          { key: "direct", label: t("#{S}.card.direct"), value: eur(card.direct_expenses_cents.positive? ? card.direct_expenses_cents : 0),
            calculation: (calculation_json(calculations.pole_expenses_calculation(@poles, card, period)) if card.direct_expenses_cents.positive?) },
          { key: "contribution", label: t("#{S}.card.contribution"), value: unlinked ? "–" : eur(card.contribution_cents, signed: true),
            calculation: (calculation_json(calculations.pole_contribution_calculation(card)) unless unlinked) }
        ],
        hours: (hours_json(card, unlinked) if card.hours.positive?) }
    end

    def hours_json(card, unlinked)
      { text: t("#{S}.card.hours", hours: financio_hours(card.hours)),
        split: t("#{S}.card.split", billable: financio_hours(card.billable_hours), semos: financio_hours(card.semos_hours)),
        billable_bar: (card.billable_hours / card.hours * 100).round(1), semos_bar: (card.semos_hours / card.hours * 100).round(1),
        per_hour_label: t("#{S}.card.per_hour"),
        per_hour: unlinked ? "–" : t("#{S}.card.per_hour_value", amount: eur(card.contribution_per_hour_cents)),
        per_hour_calculation: (calculation_json(calculations.pole_per_hour_calculation(card)) unless unlinked) }
    end

    def common_json
      total = [ @poles.common_expenses_cents, 1 ].max
      { title: t("#{S}.common.title"), hint: t("#{S}.common.hint"), total: eur(@poles.common_expenses_cents),
        items: @poles.common_lines.map do |category, cents|
          { label: financio_category_label(category), value: eur(cents), share: t("#{S}.common.share", percent: (cents * 100.0 / total).round),
            url: "/app/finances/records?#{{ structure_id: structure_param, kind: "expenses", period: period, pole: "none",
                                           category: category == Financio::Ledger::UNCLASSIFIED ? "none" : category }.to_query}" }
        end }
    end

    def pots_json
      closings = ->(count) { t("#{S}.pots.closings", count: count) }
      { title: t("#{S}.pots.title"), hint: t("#{S}.pots.hint"), empty: t("#{S}.pots.empty"), any: @pots.any?,
        items: !@pots.any? ? [] : [ { kind: "common", label: t("#{S}.pots.common"), value: eur(@pots.common_cents), negative: false, closings: closings.(@pots.count) } ] +
          @pots.pole_pots.map { { kind: "pole", label: t("#{S}.pots.pole", pole: _1.pole.label), value: eur(_1.cents), negative: _1.cents.negative?, closings: closings.(_1.count) } } +
          @pots.project_pots.map { { kind: "project", label: t("experience_statement.project_pot", project: _1.project.name), value: eur(_1.cents), negative: false, closings: closings.(_1.count) } } }
    end
  end
end
