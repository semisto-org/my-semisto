# Administratio — le rattachement d'une dépense à UN pôle. Une dépense peut en
# porter plusieurs (reprise du legacy `expenses.poles[]`). Table de jointure pure :
# exposée via son parent /administratio/expenses, jamais en propre dans l'API.
class ExpensePole < ApplicationRecord
  belongs_to :expense
  scope_regime :hub, via: :expense # ISC-204 — hub atteint via la dépense
  belongs_to :pole

  validates :pole_id, uniqueness: { scope: :expense_id }
  validate :pole_in_expense_hub

  private

  # Isolation par hub (ISC-204) : pas de rattachement à un pôle d'un autre hub.
  def pole_in_expense_hub
    return if pole.nil? || expense.nil?
    errors.add(:pole, :invalid) unless pole.hub_id == expense.hub_id
  end
end
