# 2026-11-04 — UN MERCI (Food Forest Heroes, étape 8) : un membre remercie un
# Hero pour sa mission, avec un mot. Visible sur la mission, dans le parcours
# du Hero et dans le fil de la semaine.
class MissionThank < ApplicationRecord
  belongs_to :mission
  scope_regime :hub, via: :mission # ISC-204
  belongs_to :from_member, class_name: "Member"
  belongs_to :to_member, class_name: "Member"

  normalizes :note, with: ->(v) { v.to_s.squish.presence }
  validates :note, length: { maximum: 280 }
  validate :not_to_self

  private

  def not_to_self
    errors.add(:to_member_id, :self) if from_member_id == to_member_id
  end
end
