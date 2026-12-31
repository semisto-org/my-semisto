# Administratio (finances) — un compte de trésorerie du hub : la CAISSE (kind cash,
# une seule par hub) ou un compte bancaire (kind bank). Référentiel hub-scopé (patron
# Tag/Pole, ISC-204) : PAS un recordable. Repris de legacy `bank_connections` sans les
# intégrations (GoCardless/CODA/Stripe). Le solde n'est jamais stocké — il se calcule
# comme la somme des mouvements (legacy `BankConnection#balance`).
class CashAccount < ApplicationRecord
  KINDS = %w[cash bank].freeze

  belongs_to :hub
  # 2026-07-23 — compte porté par une structure ; défaut automatique (même patron
  # que les pièces : tous les chemins de création restent valides).
  belongs_to :structure
  before_validation -> { self.structure ||= Structure.default_for(hub) if hub }
  scope_regime :hub # ISC-204
  has_many :transactions, dependent: :destroy
  has_many :coda_imports, dependent: :destroy

  validates :name, presence: true
  validates :kind, inclusion: { in: KINDS }
  # #405 — une seule caisse PAR STRUCTURE (et non plus par hub) : chaque ASBL tient
  # ses propres espèces. Garde-fou en base : index unique partiel (hub, structure)
  # sur kind = 'cash'.
  validates :kind, uniqueness: { scope: %i[hub_id structure_id] }, if: :cash_register?

  scope :ordered, -> { order(:position, :name) }
  scope :cash_registers, -> { where(kind: "cash") }

  # La caisse d'une structure du hub (créée à la demande, façon
  # `Organization#ensure_cash_account!`). #405 — `structure:` omis = structure par
  # défaut du hub, ce qui laisse exacts tous les appels de phase 1.
  # Le nom porte celui de la structure dès qu'il y en a plusieurs, sinon « Caisse »
  # reste tel quel (pas de renommage de l'existant).
  def self.cash_register_for(hub, structure: nil)
    structure ||= Structure.default_for(hub)
    hub.cash_accounts.cash_registers.find_by(structure_id: structure&.id) ||
      hub.cash_accounts.create!(name: cash_register_name_for(hub, structure), kind: "cash", structure: structure)
  end

  def self.cash_register_name_for(hub, structure)
    base = I18n.t("administratio.caisse.default_name", default: "Caisse")
    return base if structure.nil? || hub.structures.count <= 1 || structure.default?
    "#{base} · #{structure.name}"
  end

  def cash_register? = kind == "cash"

  # Solde courant = somme signée des mouvements (aucun solde stocké).
  def balance_cents = transactions.sum(:amount_cents)
  def balance_euros = balance_cents / 100.0
end
