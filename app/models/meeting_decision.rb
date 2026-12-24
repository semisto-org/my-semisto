# Une DÉCISION prise en réunion (Michael, 2026-12-17, vue réunion en cours).
#
# Rattachée à l'ÉVÉNEMENT, jamais à un point : on tranche souvent en revenant
# sur un sujet abordé plus tôt, et une décision n'a pas à suivre le point qui
# l'a vue naître quand il est reporté. Deux champs, comme dans la vue :
# « Sujet de la décision » (obligatoire) et « Ce qu'on a tranché ».
#
# Annexe hors spine d'un ScheduleEntry, comme le relevé d'actions, et avec la
# même frontière : quiconque peut ÉCRIRE au projet de l'événement consigne,
# corrige ou retire une décision (`ProjectWriteGuarded`). Elles nourrissent le
# compte rendu de Nova (`MeetingMaterial`) et le registre du type
# (`MeetingTypeLedger`), en tête des décisions extraites du compte rendu.
class MeetingDecision < ApplicationRecord
  include ProjectWriteGuarded

  SUBJECT_MAX = 200
  OUTCOME_MAX = 2000

  belongs_to :schedule_entry
  belongs_to :created_by, class_name: "User"
  # The register (Michael, 2026-12-24): who carries it, for which pole, and what
  # replaced it when the team changed its mind.
  belongs_to :owner, class_name: "User", optional: true
  belongs_to :pole, optional: true
  belongs_to :superseded_by, class_name: "MeetingDecision", optional: true

  normalizes :subject, with: ->(s) { s.to_s.squish }
  normalizes :outcome, with: ->(s) { s.to_s.strip.presence }

  validates :subject, presence: true, length: { maximum: SUBJECT_MAX }
  validates :outcome, length: { maximum: OUTCOME_MAX }

  validate :owner_of_the_hub, if: -> { owner_id.present? && will_save_change_to_owner_id? }
  validate :pole_of_the_hub, if: -> { pole_id.present? && will_save_change_to_pole_id? }
  validate :replacement_makes_sense, if: -> { superseded_by_id.present? && will_save_change_to_superseded_by_id? }

  scope :ordered, -> { order(:position, :id) }
  scope :kept, -> { where(dismissed_at: nil) }
  scope :visible_to, lambda { |viewer, hub|
    visible = Recording.visible_to(viewer, hub).active.where(recordable_type: "ScheduleEntry")
    kept.where(schedule_entry_id: visible.select(:recordable_id))
  }

  before_create { self.position = (schedule_entry.register_decisions.maximum(:position) || -1) + 1 }
  after_commit -> { schedule_entry.broadcast_meeting_live! }, on: [ :create, :update, :destroy ]

  def dismissed? = dismissed_at.present?
  def hub = schedule_entry&.bucket&.hub

  # Its own pole, else the event's, else the project's.
  def effective_pole = pole || schedule_entry.pole || (schedule_entry.bucket.pole if schedule_entry.bucket.is_a?(Project))

  # La ligne du registre : « Sujet : ce qu'on a tranché ».
  def to_line = [ subject, outcome ].compact.join(" : ")

  private

  def owner_of_the_hub
    errors.add(:owner, :invalid) unless schedule_entry&.designatable_ids([ owner_id ])&.include?(owner_id)
  end

  def pole_of_the_hub
    errors.add(:pole, :invalid) unless pole&.hub_id == hub&.id
  end

  # Another decision of the same hub, and never a circle of replacements.
  def replacement_makes_sense
    step = superseded_by
    return errors.add(:superseded_by, :invalid) if step.nil? || step.dismissed? || step.hub&.id != hub&.id

    seen = Set.new
    while step && seen.add?(step.id)
      return errors.add(:superseded_by, :invalid) if step.id == id

      step = step.superseded_by
    end
  end

  def projet_garde_ecriture = schedule_entry&.bucket
end
