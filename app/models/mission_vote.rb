# 2026-11-04 — UN « +1 » sur une mission proposée par un membre (Food Forest
# Heroes, étape 5). Un par membre ; la personne qui propose ne vote pas pour
# sa propre idée (elle la porte déjà).
class MissionVote < ApplicationRecord
  belongs_to :mission, inverse_of: :votes
  scope_regime :hub, via: :mission # ISC-204
  belongs_to :member

  validates :member_id, uniqueness: { scope: :mission_id }
  validate :not_own_idea

  private

  def not_own_idea
    errors.add(:member_id, :own_idea) if mission && mission.created_by_id == member_id
  end
end
