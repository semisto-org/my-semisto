# 2026-10-28 (Michael) — UNE ÉCHÉANCE DU WORKFLOW dans une session Academy :
# une action du workflow du type (tâche, email, événement) à une occurrence
# datée (la première journée, chaque module, chaque journée…).
#
# Le workflow du type est un gabarit ; ses échéances vivent ICI, une ligne par
# action et par occurrence (`occurrence_key` : « first_day », « each_block-1 »).
# La clé est un RANG, pas une date : une séance déplacée recalcule l'échéance
# au lieu d'en créer une seconde, et un email déjà parti ne repart pas.
#
# Ce qui a eu lieu reste tel quel ; ce qui n'a pas encore eu lieu suit le type
# (titre, moment) à chaque passage du planificateur — sauf ce que la session a
# réglé elle-même (`shift_days`, une échéance passée).
#
# Hub-scopé, pas un recordable : c'est le journal d'un automate sur la session.
# Ce qu'il produit (la tâche, l'événement, l'email) l'est, lui.
class WorkflowRun < ApplicationRecord
  # planned   — à venir (sans date tant que la session n'a pas son repère)
  # done      — fait : tâche créée, email parti, événement posé
  # review    — email prêt, attend « Relire et envoyer »
  # blocked   — email retenu : une variable n'a pas de valeur (lieu, date…)
  # suspended — session annulée
  # skipped   — passé à la main pour cette session
  # missed    — email dont la date était déjà passée au lancement : jamais envoyé
  # failed    — l'envoi a échoué ; se relance à la main
  STATUSES = %w[planned done review blocked suspended skipped missed failed].freeze
  OPEN_STATUSES = %w[planned review blocked failed].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :project
  belongs_to :step, class_name: "WorkflowStep", foreign_key: :workflow_step_id, optional: true
  belongs_to :action, class_name: "WorkflowAction", foreign_key: :workflow_action_id, optional: true
  belongs_to :todo_recording, class_name: "Recording", optional: true
  belongs_to :schedule_recording, class_name: "Recording", optional: true
  has_many :training_messages, dependent: :nullify

  validates :status, inclusion: { in: STATUSES }
  validates :kind, inclusion: { in: WorkflowAction::KINDS }
  validates :title, presence: true
  validates :shift_days, numericality: { only_integer: true, greater_than_or_equal_to: -365, less_than_or_equal_to: 365 }

  before_validation { self.hub ||= project&.hub }

  scope :chronological, -> { order(Arel.sql("due_at IS NULL, due_at ASC, id ASC")) }
  scope :open, -> { where(status: OPEN_STATUSES) }

  STATUSES.each { |s| define_method("#{s}?") { status == s } }

  def open? = OPEN_STATUSES.include?(status)

  def phase = step&.phase || "after"

  # Le message du journal (onglet « Emails ») pour un email parti.
  def journal_message = training_messages.order(:id).first

  def todo = todo_recording&.recordable

  # 2026-11-04 (Michael) — CE QUE L'ÉCHÉANCE AFFICHE. Pour le moteur, une tâche
  # est « faite » dès qu'il l'a créée (`status` done : il n'a plus rien à
  # faire). Pour la personne, elle n'est faite que COCHÉE : une tâche créée et
  # pas cochée se lit « À faire », une tâche jetée sans être cochée « Tâche
  # supprimée ». Dérivé de la tâche à chaque lecture : rien à rattraper en base.
  # Sans tâche (déjà satisfaite à la création), « Fait » reste juste.
  DISPLAY_STATUSES = (STATUSES + %w[task_open task_removed]).freeze

  def display_status
    return status unless done? && kind == "task" && todo_recording

    return "done" if todo&.completed?

    todo_recording.status == "trashed" ? "task_removed" : "task_open"
  end

  def overdue?(now = Time.current) = planned? && due_at.present? && due_at < now
end
