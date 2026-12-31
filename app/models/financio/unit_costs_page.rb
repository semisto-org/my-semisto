# v2 (F6) : « Coûts et budget » (`/app/finances/costs-and-budget`), jumeau de l'écran
# v1 `financio/unit_costs` (ISC-1547 → ISC-1549) : une formation par
# participant·e, un m² de jardin-forêt conçu, et le projet de budget de l'année
# suivante par pôle. L'export CSV reste celui de Rails (`/financio/budget.csv`).
module Financio
  class UnitCostsPage < Screen
    U = "financio.unit_costs.show".freeze

    def initialize(**options)
      super
      @unit_costs = Financio::UnitCosts.new(scope)
    end

    def as_json(*)
      { frame: frame_json, title: t("#{U}.title"), subtitle: t("#{U}.subtitle"),
        no_data: t("financio.common.no_data"), trainings: trainings_json, designs: designs_json, budget: budget_json }
    end

    private

    def trainings_json
      { title: t("#{U}.trainings.title"), hint: t("#{U}.trainings.hint"),
        columns: { training: t("#{U}.trainings.training"), participants: t("#{U}.trainings.participants"),
                   revenue_pp: t("#{U}.trainings.revenue_pp"), cost_pp: t("#{U}.trainings.cost_pp"), margin_pp: t("#{U}.trainings.margin_pp") },
        rows: @unit_costs.trainings.map do |training|
          paying = training.participants.positive?
          margin = training.per_participant(training.margin_cents)
          { id: training.project.id, name: training.project.name, url: project_reporting_path(training.project),
            totals: t("#{U}.trainings.totals", revenues: eur(training.revenues_cents), expenses: eur(training.expenses_cents)),
            participants: paying ? training.participants.to_s : "–",
            revenue_pp: per_participant(training, :revenues, paying), cost_pp: per_participant(training, :expenses, paying),
            margin_pp: { value: margin ? eur(margin, signed: true) : "–", negative: margin.to_i.negative?,
                         calculation: (calculation_json(calculations.training_calculation(training, :margin)) if margin) } }
        end }
    end

    def per_participant(training, what, paying)
      return { value: "–", calculation: nil } unless paying

      { value: eur(training.per_participant(training.public_send(:"#{what}_cents"))),
        calculation: calculation_json(calculations.training_calculation(training, what)) }
    end

    def designs_json
      rate = Financio::Settings.reference_hourly_rate_cents(hub)
      missing = @unit_costs.designs_without_area_count
      { title: t("#{U}.designs.title"),
        hint: rate ? t("#{U}.designs.hint_with_rate", rate: eur(rate)) : t("#{U}.designs.hint_without_rate"),
        none: t("#{U}.designs.none"),
        missing: (t("#{U}.designs.missing_area", count: missing) if missing.positive?),
        columns: { project: t("#{U}.designs.project"), area: t("#{U}.designs.area"), expenses: t("#{U}.designs.expenses"),
                   hours: t("#{U}.designs.hours"), per_m2: t("#{U}.designs.per_m2") },
        rows: @unit_costs.designs_with_area.map do |design|
          { id: design.project.id, name: design.project.name, url: project_reporting_path(design.project),
            area: t("#{U}.designs.m2", value: number_with_delimiter(design.area_m2.to_f.round, delimiter: " ")),
            expenses: eur(design.expenses_cents), hours: financio_hours(design.hours),
            per_m2: { value: calculations.financio_m2_amount(design.per_m2_cents), calculation: calculation_json(calculations.m2_calculation(design, rate)) } }
        end }
    end

    def budget_json
      range = @unit_costs.reference_range
      year = @unit_costs.budget_year
      { title: t("#{U}.budget.title", year: year), export: t("#{U}.budget.export"),
        export_url: financio_budget_path(structure_id: structure_param, format: :csv),
        hint: if @unit_costs.reference_complete?
                t("#{U}.budget.hint_complete", year: year - 1)
              else
                t("#{U}.budget.hint_rolling", from: l(range.first, format: :long), to: l(range.last, format: :long), year: year - 1)
              end,
        poles: @unit_costs.budget_lines.group_by(&:pole).map do |pole, lines|
          revenues = lines.select { _1.kind == :revenue }.sum(&:cents)
          expenses = lines.select { _1.kind == :expense }.sum(&:cents)
          { label: pole&.label || t("financio.common.without_pole"),
            revenues: t("#{U}.budget.revenues", amount: eur(revenues)), expenses: t("#{U}.budget.expenses", amount: eur(expenses)),
            result: eur(revenues - expenses, signed: true), negative: (revenues - expenses).negative?,
            lines: lines.map do |line|
              { kind: line.kind.to_s, kind_label: t("#{U}.budget.kinds.#{line.kind}"),
                category: line.category || t("financio.common.unclassified"), amount: eur(line.cents) }
            end }
        end }
    end
  end
end
