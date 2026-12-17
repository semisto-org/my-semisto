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

  normalizes :subject, with: ->(s) { s.to_s.squish }
  normalizes :outcome, with: ->(s) { s.to_s.strip.presence }

  validates :subject, presence: true, length: { maximum: SUBJECT_MAX }
  validates :outcome, length: { maximum: OUTCOME_MAX }

  scope :ordered, -> { order(:position, :id) }

  before_create { self.position = (schedule_entry.meeting_decisions.maximum(:position) || -1) + 1 }
  after_commit -> { schedule_entry.broadcast_meeting_live! }, on: [ :create, :update, :destroy ]

  # La ligne du registre : « Sujet : ce qu'on a tranché ».
  def to_line = [ subject, outcome ].compact.join(" : ")

  private

  def projet_garde_ecriture = schedule_entry&.bucket
end
