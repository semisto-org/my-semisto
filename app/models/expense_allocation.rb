# Administratio — la VENTILATION d'une dépense sur UN projet : montant HT affecté
# + note libre. Une dépense peut en porter plusieurs (reprise du legacy
# `expense_project_allocations`) ; la somme des ventilations ne peut pas dépasser
# le HT de la dépense (validé côté Expense). Le projet peut être de n'importe quel
# kind (plus limité aux activités Academy).
class ExpenseAllocation < ApplicationRecord
  require "bigdecimal"
  require "bigdecimal/util"

  belongs_to :expense
  include MontantsSaisis
  scope_regime :hub, via: :expense # ISC-204 — hub atteint via la dépense
  belongs_to :project

  # LE BUDGET D'UNE SESSION ACADEMY (2026-12-24) : `budget_line_id` est la dépense
  # prévue que cette part remplace (une ligne de `projects.price_estimate`),
  # `budget_line_settled` dit que plus rien n'est à venir pour elle. Vide : la
  # dépense n'était pas prévue. Voir `Academio::SessionBudget`.
  normalizes :budget_line_id, with: ->(id) { id.presence }
  before_validation :forget_budget_line_of_another_project
  validate :budget_line_in_project, if: -> { budget_line_id.present? && will_save_change_to_budget_line_id? }
  after_save :keep_the_line_the_budget_rests_on, if: -> { budget_line_id.present? && saved_change_to_budget_line_id? }

  validates :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :project_in_expense_hub

  # ── Montant en euros (saisie FR ; stockage en cents) ─────────────────────────
  def amount_euros = amount_cents ? amount_cents / 100.0 : nil

  # Un montant illisible n'est jamais lu 0 : la ventilation refuse de
  # s'enregistrer (`MontantsSaisis`).
  def amount_euros=(value)
    cents = lire_montant(:amount_euros, value)
    self.amount_cents = cents if cents
  end

  private

  # La part change de projet : la ligne était celle de l'ancien.
  def forget_budget_line_of_another_project
    self.budget_line_id = nil if persisted? && project_id_changed? && !budget_line_id_changed?
  end

  def budget_line_in_project
    return if project&.academy? && project.price_estimate_view.lines.any? { |l| l.id == budget_line_id }
    errors.add(:budget_line_id, :invalid)
  end

  # Une session qui suivait encore le modèle de son type garde sa propre copie :
  # corriger le modèle ne doit pas délier la dépense de ce qu'elle a remplacé.
  def keep_the_line_the_budget_rests_on
    project.update!(price_estimate: project.price_estimate_view.to_h) if project.price_estimate.blank?
  end

  # Isolation par hub (ISC-204) : pas de ventilation vers un projet d'un autre hub.
  def project_in_expense_hub
    return if project.nil? || expense.nil?
    errors.add(:project, :invalid) unless project.hub_id == expense.hub_id
  end
end
