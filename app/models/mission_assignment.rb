# 2026-11-04 — UN HERO SUR UNE MISSION (Food Forest Heroes, étape 2).
#
#   pending — assigné par un admin, en attente de son engagement ;
#   active  — il a accepté son engagement (note d'organisation et assurance,
#             loi du 3 juillet 2005) : il porte la mission ;
#   ended   — il a passé le relais (étape 4) : son histoire reste. `end_kind`
#             dit comment : `handover` (il passe le relais lui-même),
#             `removed` (un admin l'a retiré, motif privé dans `end_reason`),
#             `completed` (la mission est accomplie). En public, les trois se
#             disent pareil : « a passé le relais » ou « a accompli ».
#
# LA PAUSE (`paused_until`) : un Hero souffle sans quitter sa mission ; ni
# rappel ni prise de nouvelles pendant ce temps. LE RENOUVELLEMENT : un rôle
# se redit tous les six mois (« Je continue »).
#
# Un membre n'a qu'une assignation vivante par mission.
class MissionAssignment < ApplicationRecord
  STATUSES = %w[pending active ended].freeze
  LIVE = %w[pending active].freeze
  END_KINDS = %w[handover removed completed].freeze
  RENEWAL_AFTER = 6.months
  MAX_PAUSE = 3.months

  belongs_to :mission, inverse_of: :assignments
  scope_regime :hub, via: :mission # ISC-204
  belongs_to :member
  belongs_to :assigned_by, class_name: "Member", optional: true
  belongs_to :ended_by, class_name: "Member", optional: true
  # Étape 8 — le parrain ou la marraine : un Hero d'expérience qui accompagne.
  belongs_to :mentor, class_name: "Member", optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :member_id, uniqueness: { scope: :mission_id, conditions: -> { where(status: LIVE) } }, if: :live?
  validates :end_reason, :handover_note, length: { maximum: 2000 }
  validates :end_kind, inclusion: { in: END_KINDS }, allow_nil: true
  validate :pause_in_range, if: -> { paused_until && will_save_change_to_paused_until? }
  validate :member_of_the_hub, on: :create

  scope :live, -> { where(status: LIVE) }
  scope :active, -> { where(status: "active") }
  scope :pending, -> { where(status: "pending") }
  scope :ended, -> { where(status: "ended") }
  scope :not_paused, ->(on = Date.current) { where("mission_assignments.paused_until IS NULL OR mission_assignments.paused_until < ?", on) }

  def pending? = status == "pending"
  def active? = status == "active"
  def ended? = status == "ended"
  def live? = LIVE.include?(status)
  def paused?(on = Date.current) = active? && paused_until.present? && paused_until >= on

  # Un rôle se redit tous les six mois : la date de départ est la dernière
  # fois où le Hero a dit « Je continue », sinon son engagement.
  def renewal_due?(now = Time.current)
    return false unless active? && mission.role?
    since = renewed_at || engagement_accepted_at
    since.present? && since <= now - RENEWAL_AFTER
  end

  def renew!
    update!(renewed_at: Time.current, renewal_asked_at: nil)
  end

  def pause!(until_date)
    update!(paused_until: until_date)
  end

  def resume!
    update!(paused_until: nil)
  end

  # Le Hero quitte la mission : son histoire reste, sa place se rouvre, son
  # accès au projet de la mission s'en va (sauf s'il y porte une autre
  # mission vivante).
  def end!(kind:, by: nil, reason: nil, handover_note: nil)
    transaction do
      update!(status: "ended", ended_at: Time.current, end_kind: kind, ended_by: by,
              end_reason: reason.to_s.strip.presence, handover_note: handover_note.to_s.strip.presence, paused_until: nil)
      leave_project!
      mission.update!(status: "open") if kind != "completed" && mission.filled?
    end
  end

  # Le Hero accepte son engagement : il porte la mission dès aujourd'hui.
  def accept!
    update!(status: "active", engagement_accepted_at: Time.current, started_on: Date.current)
  end

  private

  def leave_project!
    project = mission.project
    user = member.user
    return unless project && user
    return if MissionAssignment.live.joins(:mission).where(member_id: member_id, missions: { project_id: project.id }).where.not(id: id).exists?
    project.project_memberships.where(user: user).destroy_all
  end

  def pause_in_range
    errors.add(:paused_until, :out_of_range) unless paused_until > Date.current && paused_until <= Date.current + MAX_PAUSE
  end

  def member_of_the_hub
    return unless mission && member
    errors.add(:member_id, :not_in_hub) unless Mission.hub_ids_for(member).include?(mission.hub_id)
  end
end
