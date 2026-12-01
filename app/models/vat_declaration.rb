# Administratio — une DÉCLARATION TVA DÉPOSÉE (audit comptable 2026-10-20,
# priorité 5). Le tableau de bord TVA calcule le trimestre en continu ; une fois
# la déclaration déposée sur Intervat, on l'inscrit ici : la date du dépôt, les
# grilles telles qu'elles sont parties (`grids`, figées), le solde, la demande
# de restitution, puis la date du paiement.
#
# Les pièces du trimestre restent modifiables (le verrou, c'est la clôture de
# l'exercice) : l'écran compare le calcul du jour aux grilles déposées et dit ce
# qui a bougé — c'est à régulariser dans la déclaration suivante.
class VatDeclaration < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure
  belongs_to :filed_by, class_name: "User", optional: true
  # Le paiement (ou la restitution) se rapproche du mouvement bancaire, comme
  # une pièce (Michael, 2026-10-22 : payer la TVA règle une dette, ce n'est pas
  # une dépense).
  has_many :reconciled_transactions, class_name: "Transaction", as: :reconciled_document,
           inverse_of: :reconciled_document

  validates :year, numericality: { only_integer: true, greater_than: 2000 }
  validates :quarter, inclusion: { in: 1..4 }
  validates :quarter, uniqueness: { scope: [ :structure_id, :year ], message: :vat_already_filed }
  validates :filed_on, presence: true
  validate :structure_liable

  # Au journal des pièces, dans la transaction du geste (comme une pièce).
  after_create { journal!("created", changeset: { "filed_on" => [ nil, filed_on.iso8601 ], "balance_cents" => [ nil, balance_cents ] }) }
  after_update do
    changes = FinanceAuditEvent.changeset_from(saved_changes)
    journal!("updated", changeset: changes) if changes.any?
  end
  after_destroy { journal!("deleted", snapshot: attributes.except("created_at", "updated_at")) }

  scope :recent_first, -> { order(year: :desc, quarter: :desc) }

  def period = VatReturn::Quarter.new(year, quarter)
  def due_on = period.due_on
  def late? = filed_on > due_on
  def paid? = paid_on.present?
  def to_pay? = balance_cents.positive?

  # Inscrit le dépôt d'un trimestre : les grilles du jour, figées. `filed_grids` :
  # un dépôt fait AVANT My Semisto (2026-10-22, la TVA T2 2026 payée en juillet) —
  # les grilles telles qu'elles sont parties sur Intervat, le solde en découle.
  def self.file!(vat_return, filed_on:, restitution: false, notes: "", user: Current.user, filed_grids: nil)
    grids = filed_grids ? filed_grids.to_h { |g, v| [ g.to_s, v.to_i ] }.reject { |_, v| v.zero? } : vat_return.grids.transform_values(&:to_i)
    balance = filed_grids ? grids["71"].to_i - grids["72"].to_i : vat_return.balance
    create!(hub: vat_return.hub, structure: vat_return.structure,
            year: vat_return.quarter.year, quarter: vat_return.quarter.number,
            filed_on: filed_on, grids: grids,
            balance_cents: balance, restitution_requested: restitution == true && balance.negative?,
            notes: notes.to_s, filed_by: user)
  end

  # Ce qui a bougé depuis le dépôt : { "03" => [déposé, aujourd'hui], … }.
  def drift(vat_return)
    now = vat_return.grids
    (grids.keys | now.keys).sort.each_with_object({}) do |grid, diff|
      before = grids[grid].to_i
      after = now[grid].to_i
      diff[grid] = [ before, after ] if before != after
    end
  end

  # Le journal des pièces range la déclaration sous sa structure.
  def journal_hub_id = hub_id
  def journal_structure_id = structure_id
  def piece_reference = I18n.t("administratio.tva.declaration_reference", quarter: period.label)
  # Le libellé que les écrans de mouvements affichent pour la pièce rapprochée.
  def name = piece_reference

  private

  def journal!(action, changeset: {}, snapshot: nil)
    FinanceAuditEvent.record!(self, action, changeset: changeset, snapshot: snapshot)
  end

  def structure_liable
    errors.add(:structure, :vat_franchise) if structure&.franchise?
  end
end
