# LA RÈGLE DE CONTRIBUTION D'UN PÔLE AU POT COMMUN (2026-10-07).
#
# « Chaque pôle contribue, de manière différente, au pot de Semisto et à son
# propre pot » (Michael). Une règle dit COMMENT : une base, un taux, une date
# d'effet. Aujourd'hui une seule base existe — le bénéfice net d'une activité
# (`net_profit`), celle de l'Academy ; le Design (15 % du facturé) et la
# Pépinière viendront s'y brancher en ajoutant la leur à `BASES`.
#
# UNE RÈGLE NE SE CORRIGE PAS, ELLE SE REMPLACE. Changer le taux, c'est poser
# une nouvelle règle à une nouvelle date : les activités d'avant gardent celle
# qui valait pour elles. C'est la date de la PREMIÈRE SÉANCE d'une activité qui
# dit quelle règle la gouverne (`in_force_on`).
class ContributionRule < ApplicationRecord
  BASES = %w[net_profit].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :pole
  belongs_to :created_by, class_name: "User", optional: true
  has_many :closings, class_name: "ContributionClosing", dependent: :restrict_with_error

  validates :base, inclusion: { in: BASES }
  validates :rate_percent, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
  validates :effective_from, presence: true, uniqueness: { scope: :pole_id }
  validate :pole_du_meme_hub

  # La règle qui gouverne une activité de ce pôle commençant `date`.
  def self.in_force_on(pole, date)
    return nil if pole.nil? || date.nil?
    where(pole_id: pole.id).where(effective_from: ..date).order(effective_from: :desc).first
  end

  # La règle en vigueur aujourd'hui pour ce pôle, s'il en a une.
  def self.current_for(pole) = in_force_on(pole, Date.current)

  # Le partage d'un bénéfice net entre les deux pots : [pot commun, pot du pôle].
  # Une PERTE ne se partage pas (décision du 2026-10-07) : le pot commun reçoit
  # zéro et le pot du pôle porte toute la perte.
  def self.split(net_cents, rate_percent)
    common = net_cents.positive? ? (net_cents * rate_percent / 100.0).round : 0
    [ common, net_cents - common ]
  end

  def pole_rate_percent = 100 - rate_percent

  private

  def pole_du_meme_hub
    errors.add(:pole_id, :invalid) if pole && pole.hub_id != hub_id
  end
end
