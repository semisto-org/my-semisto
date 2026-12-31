# Administratio — une RÉGULARISATION de TVA (2026-10-22) : un montant saisi à la
# main dans la déclaration d'un trimestre, en grille 61 (en faveur de l'État :
# une déclaration passée a sous-déclaré) ou 62 (en faveur du déclarant). Né de
# l'écart du T2 2026 déposé (+29,50 € de TVA due), régularisé au T3. Toujours un
# montant positif ; la grille dit le sens. Au journal des pièces comme une
# déclaration.
class VatAdjustment < ApplicationRecord
  GRIDS = %w[61 62].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure
  belongs_to :created_by, class_name: "User", optional: true

  validates :year, numericality: { only_integer: true, greater_than: 2000 }
  validates :quarter, inclusion: { in: 1..4 }
  validates :grid, inclusion: { in: GRIDS }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :reason, presence: true
  # Un trimestre couvert par un exercice CLÔTURÉ de la structure ne reçoit plus
  # de régularisation et ne perd plus les siennes (même verrou que les pièces,
  # FiscalYearGuarded) : la correction se passe dans un trimestre ouvert.
  validate :fiscal_year_open
  before_destroy :fiscal_year_open_for_removal, prepend: true

  after_create { journal!("created", changeset: { "grid" => [ nil, grid ], "amount_cents" => [ nil, amount_cents ] }) }
  after_destroy { journal!("deleted", snapshot: attributes.except("created_at", "updated_at")) }

  scope :for_quarter, ->(quarter) { where(year: quarter.year, quarter: quarter.number) }

  # L'exercice clôturé de la structure qui couvre le trimestre (son premier ou
  # son dernier jour), s'il y en a un.
  def self.closed_fiscal_year(structure_id, quarter)
    [ quarter.range.first, quarter.range.last ].filter_map { |d| FiscalYear.closed_covering(structure_id, d) }.first
  end

  def period = VatReturn::Quarter.new(year, quarter)
  # Effet sur le solde : + dû à l'État (61), − en faveur du déclarant (62).
  def signed_cents = grid == "61" ? amount_cents : -amount_cents

  def journal_hub_id = hub_id
  def journal_structure_id = structure_id
  def piece_reference = I18n.t("administratio.tva.adjustments.reference", quarter: period.label, grid: grid)

  private

  def fiscal_year_open
    return unless year && quarter.in?(1..4)
    the_year = self.class.closed_fiscal_year(structure_id, period)
    the_year ||= self.class.closed_fiscal_year(structure_id_in_database, VatReturn::Quarter.new(year_in_database, quarter_in_database)) if persisted?
    errors.add(:base, :fiscal_year_closed, label: the_year.label, structure: the_year.structure.name) if the_year
  end

  def fiscal_year_open_for_removal
    year = self.class.closed_fiscal_year(structure_id_in_database, VatReturn::Quarter.new(year_in_database, quarter_in_database))
    return unless year
    errors.add(:base, :fiscal_year_closed, label: year.label, structure: year.structure.name)
    throw :abort
  end

  def journal!(action, changeset: {}, snapshot: nil)
    FinanceAuditEvent.record!(self, action, changeset: changeset, snapshot: snapshot)
  end
end
