# ISC-1547 → ISC-1549 — CE QUE COÛTE VRAIMENT CE QU'ON FAIT, et le projet de
# budget qui en découle.
#
# Les chiffres qui font décider des prix et des priorités en réunion
# stratégique : une formation par participant·e, un m² de jardin-forêt conçu.
# Et, pour l'AG 2027 (décision du 2026-09-23 : le budget se vote là, après
# l'analyse des comptes 2026), un projet de budget PRÉ-REMPLI à partir du
# réalisé — pas un modèle de budget, un point de départ exportable.
module Financio
  class UnitCosts
    Training = Struct.new(:project, :participants, :revenues_cents, :expenses_cents, keyword_init: true) do
      def margin_cents = revenues_cents - expenses_cents
      def per_participant(cents) = participants.positive? ? (cents.to_f / participants).round : nil
    end
    Design = Struct.new(:project, :area_m2, :expenses_cents, :hours, :hours_value_cents, keyword_init: true) do
      def cost_cents = expenses_cents + hours_value_cents.to_i
      def per_m2_cents = area_m2.to_f.positive? ? (cost_cents / area_m2.to_f).round : nil
    end
    BudgetLine = Struct.new(:pole, :kind, :category, :cents, keyword_init: true)

    attr_reader :scope

    def initialize(scope)
      @scope = scope
    end

    # ISC-1547 — les formations : recettes (inscriptions payées + autres
    # recettes liées, comme le bilan d'Academy) et dépenses ventilées, divisées
    # par les participant·es qui ont payé. Le bilan d'Academy fait foi : on le
    # lit, on ne le recalcule pas.
    def trainings
      @trainings ||= begin
        activities = scope.hub.projects.where(kind: "academy").to_a
        reports = Academio::ActivityFinancialReport.for_activities(scope.hub, activities)
        paying = paying_participants(activities.map(&:id))
        reports.filter_map do |report|
          next unless report.any?
          Training.new(project: report.activity, participants: paying[report.activity.id].to_i,
                       revenues_cents: report.inscriptions_cents + report.other_revenue_cents,
                       expenses_cents: report.expenses_cents)
        end.sort_by { -_1.revenues_cents }
      end
    end

    # ISC-1548 — un m² de design : dépenses ventilées, plus les heures
    # valorisées au taux de référence SI l'équipe l'a fixé (sinon on ne
    # valorise rien, et l'écran le dit).
    def designs
      @designs ||= begin
        projects = scope.hub.projects.where(kind: "design").to_a
        ids = projects.map(&:id)
        expenses = ExpenseAllocation.joins(:expense).where(expenses: { hub_id: scope.hub.id }, project_id: ids).group(:project_id).sum(:amount_cents)
        hours = DesignPortfolio.hours_by_project(scope, ids)
        rate = Settings.reference_hourly_rate_cents(scope.hub)
        projects.filter_map do |project|
          h = hours[project.id].values.sum
          next if h.zero? && expenses[project.id].to_i.zero?
          Design.new(project: project, area_m2: project.design_area_m2, expenses_cents: expenses[project.id].to_i,
                     hours: h, hours_value_cents: rate && (h * rate).round)
        end.sort_by { -(_1.per_m2_cents || -1) }
      end
    end

    def designs_with_area = designs.select { _1.area_m2.to_f.positive? }
    def designs_without_area_count = designs.count { _1.area_m2.to_f <= 0 }

    # ISC-1549 — le projet de budget : le réalisé de l'année de référence, par
    # pôle et par catégorie, recettes et dépenses. L'année de référence est la
    # dernière année COMPLÈTE avant l'année budgétée (2026 pour 2027) ; tant
    # qu'elle n'est pas finie, on prend les 12 derniers mois et l'écran le dit.
    def budget_year = scope.today.year + 1

    def reference_range
      reference = Date.new(budget_year - 1, 12, 31)
      reference <= scope.today ? Date.new(budget_year - 1, 1, 1)..reference : ((scope.today << 12) + 1)..scope.today
    end

    def reference_complete? = reference_range.last == Date.new(budget_year - 1, 12, 31)

    def budget_lines
      @budget_lines ||= begin
        range = reference_range
        poles = scope.hub.poles.index_by(&:id)
        revenue = scope.revenues_in(range).group(:pole_id, :category).sum(:amount_excl_vat_cents).map do |(pole_id, category), cents|
          BudgetLine.new(pole: poles[pole_id], kind: :revenue, category: category.to_s.strip.presence, cents: cents)
        end
        expense = Hash.new(0)
        scope.expenses_in(range).includes(:expense_poles).find_each do |e|
          ids = e.expense_poles.map(&:pole_id).presence || [ nil ]
          ids.each { expense[[ _1, e.category.to_s.strip.presence ]] += e.amount_excl_vat_cents.to_i / ids.size }
        end
        expenses = expense.map { |(pole_id, category), cents| BudgetLine.new(pole: poles[pole_id], kind: :expense, category: category, cents: cents) }
        (revenue + expenses).sort_by { [ _1.pole ? _1.pole.position : 999, _1.kind == :revenue ? 0 : 1, -_1.cents ] }
      end
    end

    private

    # Les participant·es qui ont effectivement payé, par activité — même
    # chemin que le bilan d'Academy (paiement → participant → recording actif).
    def paying_participants(activity_ids)
      return {} if activity_ids.empty?
      Payment.where(status: "paid").joins(participant: :recording)
             .where(recordings: { bucket_id: activity_ids, status: "active" })
             .group("recordings.bucket_id").distinct.count(:participant_id)
    end
  end
end
