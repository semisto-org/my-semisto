# Administratio — le BUDGET ANNUEL d'une structure (audit comptable 2026-10-20,
# priorité 6). Une ASBL vote son budget en assemblée générale (décision du
# 2026-09-23 : le budget se vote à l'AG, après l'analyse des comptes de l'année
# écoulée) ; on le suit ensuite contre le réalisé, ligne par ligne.
#
# Un budget = une structure × une année, des lignes (`BudgetLine`) par pôle et
# par catégorie, recettes et dépenses, en HTVA comme le compte de résultats. Il
# naît vide ou PRÉ-REMPLI du réalisé de l'année d'avant (`prefill!`) : un point
# de départ, que l'équipe ajuste avant l'AG.
#
# Approuvé par une AG, il se FIGE : ses lignes ne bougent plus, parce que le
# budget voté est celui contre lequel on mesure l'année. Un admin peut retirer
# l'approbation (une erreur de saisie, une AG qui revote un budget rectifié).
#
# Le réalisé se lit dans les pièces (`BudgetComparison`), jamais recopié ici.
class Budget < ApplicationRecord
  STATUSES = %w[draft approved].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure
  belongs_to :approved_by_assembly, class_name: "GeneralAssembly", optional: true
  has_many :lines, -> { order(:kind, :position, :id) }, class_name: "BudgetLine", dependent: :destroy, inverse_of: :budget

  validates :year, presence: true, numericality: { only_integer: true, greater_than: 2000, less_than: 2200 }
  validates :year, uniqueness: { scope: :structure_id }
  validates :status, inclusion: { in: STATUSES }
  validates :approved_by_assembly, presence: true, if: :approved?
  validate :assembly_of_the_structure
  before_destroy :keep_if_approved, prepend: true

  scope :recent_first, -> { order(year: :desc) }

  def approved? = status == "approved"
  def draft? = status == "draft"
  def range = Date.new(year, 1, 1)..Date.new(year, 12, 31)

  def revenue_lines = lines.select { |l| l.kind == "revenue" }
  def expense_lines = lines.select { |l| l.kind == "expense" }
  def revenues_cents = revenue_lines.sum(&:amount_cents)
  def expenses_cents = expense_lines.sum(&:amount_cents)
  def result_cents = revenues_cents - expenses_cents

  def comparison(today: Date.current) = BudgetComparison.new(self, today: today)

  # Les années qu'on peut budgéter pour une structure : celles qui ont déjà un
  # budget, plus l'année en cours et la suivante.
  def self.years_for(structure, today: Date.current)
    (where(structure: structure).pluck(:year) + [ today.year, today.year + 1 ]).uniq.sort.reverse
  end

  # Le budget de l'année, ou celui qu'on peut créer (non enregistré).
  def self.for(structure, year)
    find_or_initialize_by(hub_id: structure.hub_id, structure_id: structure.id, year: year)
  end

  # Le réalisé de l'année précédente, ligne par ligne (pôle × catégorie), arrondi
  # à l'euro : on budgète des ordres de grandeur, pas des centimes.
  def prefill!
    if approved?
      errors.add(:base, :budget_approved)
      raise ActiveRecord::RecordInvalid, self
    end
    transaction do
      save! if new_record?
      lines.destroy_all
      previous = BudgetComparison.actuals(hub, structure, Date.new(year - 1, 1, 1)..Date.new(year - 1, 12, 31))
      previous.sort_by { |key, actual| [ key.kind, -actual.cents ] }.each_with_index do |(key, actual), index|
        next unless actual.cents.positive?
        lines.create!(kind: key.kind, pole_id: key.pole_id, category: actual.label,
                      amount_cents: (actual.cents / 100.0).round * 100, position: index)
      end
    end
    lines.reset
    self
  end

  # L'AG approuve : le budget se fige.
  def approve!(assembly)
    update!(status: "approved", approved_by_assembly: assembly)
  end

  def withdraw_approval!
    update!(status: "draft", approved_by_assembly: nil)
  end

  private

  # Un budget voté ne se supprime pas : on retire d'abord l'approbation. Le hub
  # ou la structure qui disparaît l'emporte, lui.
  def keep_if_approved
    return if !approved? || destroyed_by_association
    errors.add(:base, :budget_approved)
    throw :abort
  end

  def assembly_of_the_structure
    return unless approved_by_assembly
    errors.add(:approved_by_assembly, :invalid) if approved_by_assembly.structure_id != structure_id
  end
end
