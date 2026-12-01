class Pole < ApplicationRecord
  CANONICAL_KEYS = %w[design_lab academy nursery in_situ].freeze
  DEFAULT_LABELS = {
    "design_lab" => "Design Lab", "academy" => "Academy",
    "nursery" => "Pépinière-école", "in_situ" => "In Situ"
  }.freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  has_many :projects, dependent: :nullify
  has_many :subsidies, dependent: :nullify
  has_many :budget_lines, dependent: :nullify # priorité 6 — une ligne de budget survit au pôle (frais communs)
  has_many :contribution_rules, dependent: :destroy # sa contribution au pot commun
  # Son portefeuille Semos (D21) : il encaisse les débouchés qu'il vend.
  has_many :semos_accounts, dependent: :restrict_with_error
  has_many :semos_outlets, dependent: :restrict_with_error
  has_many :invoice_email_templates, dependent: :destroy # le message de ses factures (2026-10-29)

  def semos_wallet = semos_accounts.open.first

  validates :label, presence: true

  # Le projet « maison » du pôle : celui où son équipe range ses documents, ses
  # tâches et son salon (en prod : « Academy », « Design Labs », « Food Forest
  # Heroes »). Ce n'est pas une colonne : c'est le projet ordinaire du pôle, mis à
  # la une s'il y en a plusieurs, le plus ancien sinon. Les projets d'activité
  # (`academy`), les chantiers (`design`), le QG et le Builder n'en sont jamais —
  # un pôle Academy compte des dizaines de sessions, aucune n'est sa maison.
  KINDS_HORS_MAISON = %w[academy design hq builder].freeze

  def projet_maison
    projects.where(is_template: false, status: "active").where.not(kind: KINDS_HORS_MAISON)
            .order(featured: :desc, created_at: :asc, id: :asc).first
  end
end
