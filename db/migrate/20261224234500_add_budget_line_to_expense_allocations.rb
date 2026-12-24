# Academy budget (2026-12-24): the planned cost (a line of the session's
# `projects.price_estimate`) that this share of a real expense replaces, and
# whether that cost is now settled or still has something to come.
class AddBudgetLineToExpenseAllocations < ActiveRecord::Migration[8.1]
  def change
    add_column :expense_allocations, :budget_line_id, :string
    add_column :expense_allocations, :budget_line_settled, :boolean, null: false, default: true
  end
end
