# 2026-10-28 (Michael) — ce qu'une étape du workflow CRÉE : une tâche, un email
# ou un événement de calendrier. Une ligne par action, des colonnes par genre
# (les colonnes d'un autre genre restent vides) : c'est plus lisible qu'un
# jsonb, et l'API les expose telles quelles.
class WorkflowAction < ApplicationRecord
  KINDS = %w[task email event].freeze

  # Qui tient la tâche. Des RÔLES, pas des personnes : chaque session dira qui
  # tient chaque rôle (étape suivante du chantier).
  ROLES = %w[coordination trainers communication administration].freeze

  # La donnée qui coche la tâche toute seule, quand elle existe dans la session.
  AUTO_CHECKS = %w[trainers location dates prices website expenses payments].freeze

  RECIPIENTS = %w[participants trainers coordination].freeze
  SEND_MODES = %w[auto review].freeze

  # Les variables qu'un email peut citer, remplacées à l'envoi.
  VARIABLES = %w[prenom activite session date_debut heure_debut lieu adresse_lieu
                 lien_covoiturage lien_my_semisto liste_participants echeance].freeze

  belongs_to :step, class_name: "WorkflowStep", foreign_key: :workflow_step_id, inverse_of: :actions
  scope_regime :hub, via: :step # ISC-204

  has_rich_text :body

  normalizes :title, :subject, with: ->(t) { t.to_s.squish }

  validates :kind, inclusion: { in: KINDS }
  validates :title, presence: true, length: { maximum: 160 }
  validates :assignee_role, inclusion: { in: ROLES }, allow_blank: true
  validates :auto_check, inclusion: { in: AUTO_CHECKS }, allow_blank: true
  validates :send_mode, inclusion: { in: SEND_MODES }
  validates :due_offset_days, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 365 }, allow_nil: true
  validates :duration_minutes, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 1440 }, allow_nil: true
  validate :recipients_known
  validates :subject, presence: true, if: :email?
  validate :recipients_present, if: :email?

  KINDS.each { |k| define_method("#{k}?") { kind == k } }

  def recipients=(value)
    super(Array(value).map(&:to_s).reject(&:blank?).uniq)
  end

  # Les variables citées dans l'objet et le message, et celles qui n'existent pas
  # (faute de frappe) : l'éditeur les signale avant qu'un email parte avec
  # « {lieux} » en clair.
  def cited_variables
    "#{subject} #{body&.to_plain_text}".scan(/\{([a-z_]+)\}/).flatten.uniq
  end

  def unknown_variables = cited_variables - VARIABLES

  private

  def recipients_known
    unknown = recipients - RECIPIENTS
    errors.add(:recipients, :inclusion) if unknown.any?
  end

  def recipients_present
    errors.add(:recipients, :blank) if recipients.empty?
  end
end
