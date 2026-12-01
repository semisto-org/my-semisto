# Priorité 6 — le budget annuel d'une structure, à l'API : ses lignes avec leur
# réalisé (`BudgetComparison`), les rangées hors budget et les totaux.
class BudgetResource
  include Alba::Resource
  root_key :budget, :budgets
  attributes :id, :structure_id, :year, :status, :approved_by_assembly_id, :notes
  attribute(:revenues_cents, &:revenues_cents)
  attribute(:expenses_cents, &:expenses_cents)
  attribute(:result_cents, &:result_cents)

  # Le détail (show) : passé en `params: { comparison: true }`.
  attribute(:comparison) do |budget|
    next unless params[:comparison]
    cmp = budget.comparison
    row = lambda do |r|
      { line_id: r.line&.id, kind: r.kind, pole_id: r.pole&.id, pole: r.pole&.label, category: r.category,
        budget_cents: r.budget_cents, actual_cents: r.actual_cents, variance_cents: r.variance_cents,
        ratio: r.ratio&.round(4), unfavorable: r.unfavorable?, unbudgeted: r.unbudgeted? }
    end
    { year_elapsed: cmp.elapsed.round(4),
      totals: { revenues: { budget_cents: cmp.total("revenue", :budget_cents), actual_cents: cmp.total("revenue", :actual_cents) },
                expenses: { budget_cents: cmp.total("expense", :budget_cents), actual_cents: cmp.total("expense", :actual_cents) },
                result: { budget_cents: cmp.budget_result_cents, actual_cents: cmp.actual_result_cents } },
      rows: cmp.rows.map(&row) }
  end
end
