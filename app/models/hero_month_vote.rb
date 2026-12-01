# 2026-11-04 — UNE VOIX pour le Hero du mois (Food Forest Heroes, étape 8),
# décision du 2026-11-03 : les membres votent du 1er au 7 pour le mois écoulé,
# une voix chacun, jamais pour soi, parmi ceux qui ont semé ce mois-là. Aucun
# geste d'admin : le résultat se lit dès le 8.
class HeroMonthVote < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :voter, class_name: "Member"
  belongs_to :candidate, class_name: "Member"

  validates :voter_id, uniqueness: { scope: %i[hub_id month] }
  validate :not_for_self

  private

  def not_for_self
    errors.add(:candidate_id, :self) if voter_id == candidate_id
  end
end
