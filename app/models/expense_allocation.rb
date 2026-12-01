# Administratio — la VENTILATION d'une dépense sur UN projet : montant HT affecté
# + note libre. Une dépense peut en porter plusieurs (reprise du legacy
# `expense_project_allocations`) ; la somme des ventilations ne peut pas dépasser
# le HT de la dépense (validé côté Expense). Le projet peut être de n'importe quel
# kind (plus limité aux activités Academy).
class ExpenseAllocation < ApplicationRecord
  require "bigdecimal"
  require "bigdecimal/util"

  belongs_to :expense
  scope_regime :hub, via: :expense # ISC-204 — hub atteint via la dépense
  belongs_to :project

  validates :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :project_in_expense_hub

  # ── Montant en euros (saisie FR ; stockage en cents) ─────────────────────────
  def amount_euros = amount_cents ? amount_cents / 100.0 : nil

  def amount_euros=(value)
    self.amount_cents = value.blank? ? 0 : (BigDecimal(value.to_s.tr(",", ".").strip) * 100).round
  rescue ArgumentError
    self.amount_cents = 0
  end

  private

  # Isolation par hub (ISC-204) : pas de ventilation vers un projet d'un autre hub.
  def project_in_expense_hub
    return if project.nil? || expense.nil?
    errors.add(:project, :invalid) unless project.hub_id == expense.hub_id
  end
end
