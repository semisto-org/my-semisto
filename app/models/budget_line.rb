# Administratio — une LIGNE du budget annuel (priorité 6) : une recette ou une
# dépense prévue, pour un pôle (ou aucun : les frais communs) et une catégorie
# (le libellé des pièces, ou aucune : « le reste du pôle »), en cents HTVA.
#
# Une ligne d'un budget approuvé ne bouge plus : le budget voté par l'AG est
# celui contre lequel on mesure l'année.
class BudgetLine < ApplicationRecord
  KINDS = %w[revenue expense].freeze

  belongs_to :budget, inverse_of: :lines
  scope_regime :hub, via: :budget # ISC-204
  belongs_to :pole, optional: true

  before_validation { self.category = category.to_s.squish.presence }
  validates :kind, inclusion: { in: KINDS }
  validates :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :pole_in_hub
  validate :budget_not_approved
  before_destroy :keep_if_budget_approved, prepend: true

  def revenue? = kind == "revenue"

  # La clé qui rapproche la ligne du réalisé (`BudgetComparison`).
  def key = BudgetComparison::Key.new(kind: kind, pole_id: pole_id, category: BudgetComparison.normalize(category))

  private

  def pole_in_hub
    errors.add(:pole, :invalid) if pole && budget && pole.hub_id != budget.hub_id
  end

  def budget_not_approved
    errors.add(:base, :budget_approved) if budget&.approved? && !budget.status_changed?
  end

  def keep_if_budget_approved
    return if !budget&.approved? || destroyed_by_association
    errors.add(:base, :budget_approved)
    throw :abort
  end
end
