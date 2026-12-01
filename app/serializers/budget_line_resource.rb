# Priorité 6 — une ligne du budget annuel, à l'API.
class BudgetLineResource
  include Alba::Resource
  root_key :budget_line, :budget_lines
  attributes :id, :budget_id, :kind, :pole_id, :category, :amount_cents, :position, :notes
end
