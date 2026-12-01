# LES RÈGLES DES SEMOS D'UN HUB (epic #826, décisions D9/D22 du plan Semos).
#
# Fonte, part des factures versée au pot commun, part offerte au client, crédit
# initial, plancher, étalement de l'historique, date de coupure : tout ce qui
# règle la monnaie vit ici, jamais en constante dans le code.
#
# UNE RÈGLE NE SE CORRIGE PAS, ELLE SE REMPLACE (patron ContributionRule) :
# changer la fonte, c'est poser une nouvelle règle à une nouvelle date. Une règle
# déjà en vigueur est en lecture seule ; seule une règle encore à venir peut être
# retouchée. Chaque écriture du grand livre copie la règle qui l'a produite
# (`SemosEntry#policy_snapshot`) : indexer un taux ne réécrit jamais le passé.
#
# Un hub sans règle n'a pas de Semos : le grand livre refuse d'y écrire. C'est
# l'interrupteur de D9 (v1 activée sur le hub Semisto seul).
class SemosPolicy < ApplicationRecord
  # Les réglages ratifiés par Michael × Eric le 2026-09-20 (D28) : la première
  # règle du hub Semisto. Le simulateur les a calibrés ; Réglages du hub › Semos
  # les fera évoluer.
  RATIFIED_2026_09_20 = {
    demurrage_rate_bp: 300,             # fonte 3 %/mois
    invoice_fee_rate_bp: 500,           # 5 % des factures → pot commun
    supplies_fee_rate_bp: 100,          # 1 % sur les fournitures (exemple pépinière du cahier)
    client_share_rate_bp: 500,          # 5 % de la facture offerts au client (D25)
    initial_credit_cents: 500,          # 5 Semos à l'activation
    member_floor_cents: -500,           # découvert jusqu'à −5 Semos
    reference_hourly_rate_cents: 4_000, # 40 € = 1 Semos, pour convertir une part de facture
    history_spread_months: 120          # historique étalé sur 10 ans
  }.freeze

  SNAPSHOT_ATTRIBUTES = (RATIFIED_2026_09_20.keys + %i[history_cutoff_on]).freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :created_by, class_name: "User", optional: true
  has_many :entries, class_name: "SemosEntry", foreign_key: :policy_id, dependent: :restrict_with_error

  validates :effective_from, presence: true, uniqueness: { scope: :hub_id }
  validates :demurrage_rate_bp, :invoice_fee_rate_bp, :supplies_fee_rate_bp, :client_share_rate_bp,
    numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 10_000 }
  validates :initial_credit_cents, :reference_hourly_rate_cents,
    numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :reference_hourly_rate_cents, numericality: { greater_than: 0 }
  validates :member_floor_cents, numericality: { only_integer: true, less_than_or_equal_to: 0 }
  validates :history_spread_months, numericality: { only_integer: true, greater_than: 0 }

  scope :chronological, -> { order(:effective_from) }

  # La règle qui gouverne `date` dans ce hub, s'il en a une.
  def self.in_force_on(hub, date)
    return nil if hub.nil? || date.nil?
    where(hub_id: hub.id).where(effective_from: ..date).order(effective_from: :desc).first
  end

  def self.current_for(hub) = in_force_on(hub, Date.current)

  # Une règle entrée en vigueur ne bouge plus : on en pose une nouvelle.
  def readonly?
    return super if new_record?
    in_force? || super
  end

  def in_force? = effective_from_was.present? && effective_from_was <= Date.current

  # Ce que chaque écriture recopie de la règle qui l'a produite.
  def snapshot
    SNAPSHOT_ATTRIBUTES.index_with { |attr| self[attr].is_a?(Date) ? self[attr].iso8601 : self[attr] }
                       .merge("policy_id" => id, "effective_from" => effective_from.iso8601)
                       .transform_keys(&:to_s)
  end
end
