# « Ça m'intéresse » : un membre lève la main pour une mission, avec un petit
# mot publié sur la mission (Michael). Une fois par mission ; il peut le
# retirer.
class MissionInterest < ApplicationRecord
  belongs_to :mission, inverse_of: :interests
  scope_regime :hub, via: :mission # ISC-204
  belongs_to :member

  normalizes :note, with: ->(v) { v.to_s.strip.presence }

  validates :member_id, uniqueness: { scope: :mission_id }
  validates :note, length: { maximum: 500 }

  # 2026-12-01 (Michael) — Cécile s'est inscrite à des missions et personne n'a
  # été prévenu : un « Ça m'intéresse » ne partait nulle part, alors que l'alerte
  # d'une mission promet que « l'équipe du hub te recontacte ». Le référent (à
  # défaut, les admins du hub) reçoit maintenant un e-mail à chaque main levée,
  # avec le petit mot. Posé sur le modèle : l'interface et l'API y passent.
  after_create_commit :notify_referent

  private

  def notify_referent
    return if mission.referent_id.present? && mission.referent_id == member_id
    MissionMailer.interest(self).deliver_later
  end
end
