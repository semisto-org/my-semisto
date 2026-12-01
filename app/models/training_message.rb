# 2026-10-24 — UN EMAIL ÉCRIT AUX PARTICIPANT·ES d'une session Academy (infos
# pratiques, changement de lieu, rappel du matériel…), depuis l'onglet « Emails »
# de la formation.
#
# Demande de Michael : que ça ressemble à un email envoyé de Gmail, à la main.
#   • PAS DE GABARIT : ni logo ni cadre, le texte tel qu'écrit, puis une ligne
#     de pied (le lien vers la page de l'activité sur My Semisto et l'adresse à
#     utiliser pour s'y connecter) ;
#   • il part DE formations@semisto.org, réponses à formations@ ;
#   • en UNE fois, comme dans Gmail : adresses visibles (À : tout le monde, pour
#     qu'un « répondre à tous » ait du sens) ou en Cci (À : formations@, les
#     participant·es en copie cachée) — `recipients_mode` ;
#   • les animateur·rices de la session en Cc (`cc_addresses`, figées à l'envoi).
#
# Le canal (`TrainingMessages::Delivery`) est l'API Gmail de formations@ quand son
# jeton est posé — le message apparaît alors dans ses Envoyés — sinon le mailer
# de l'app, avec formations@ en copie.
#
# Hub-scopé, PAS un recordable (même patron que `ExperienceBroadcast` et
# `AcademyEmailDelivery`) : c'est le journal d'un geste fait sur la formation.
# Envoyer au nom d'un projet est une écriture sur ce projet : la garde ISC-1072
# s'applique (lecteur seul → refus).
class TrainingMessage < ApplicationRecord
  include ProjectWriteGuarded

  RECIPIENTS_MODES = %w[bcc visible].freeze
  STATUSES = %w[sending sent failed].freeze
  CHANNELS = %w[gmail mailer].freeze
  # Une page de pièces jointes raisonnable : Gmail refuse au-delà de 25 Mo par
  # message (encodage compris, ~18 Mo de fichiers).
  MAX_ATTACHMENTS_BYTES = 18.megabytes

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :project
  belongs_to :author, class_name: "User"
  belongs_to :source_message, class_name: "TrainingMessage", optional: true
  # 2026-10-28 — un email parti du workflow de la session (et non écrit à la main).
  belongs_to :workflow_run, optional: true

  has_rich_text :body
  # `dependent: false` : une pièce jointe peut être le fichier d'un document de
  # la formation (même blob, attaché deux fois) — le purger emporterait le
  # document. Un message ne se supprime pas de toute façon.
  has_many_attached :files, dependent: false

  has_many :recipients, class_name: "TrainingMessageRecipient", inverse_of: :training_message, dependent: :destroy

  normalizes :subject, with: ->(s) { s.to_s.squish }

  validates :subject, presence: true, length: { maximum: 200 }
  validates :recipients_mode, inclusion: { in: RECIPIENTS_MODES }
  validates :status, inclusion: { in: STATUSES }
  validates :channel, inclusion: { in: CHANNELS }, allow_nil: true
  validate :body_present
  validate :same_hub
  validate :academy_project
  validate :attachments_size

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :sent, -> { where(status: "sent") }
  scope :written, -> { where(workflow_run_id: nil) }

  def bcc? = recipients_mode == "bcc"
  def sent? = status == "sent"
  def failed? = status == "failed"
  def sending? = status == "sending"

  # Ceux qui l'ont reçu (envoi d'origine et rattrapages), dans l'ordre d'envoi.
  def delivered_recipients = recipients.reject(&:excluded)

  # Les messages des AUTRES sessions de la même activité (et les précédents de
  # celle-ci), d'où l'on peut repartir : « les infos pratiques de l'an passé ».
  def self.reusable_for(project)
    scope = where(hub_id: project.hub_id).sent.includes(:project).recent_first
    if project.training_type_id
      scope.joins(:project).where(projects: { training_type_id: project.training_type_id })
    else
      scope.where(project_id: project.id)
    end
  end

  private

  def projet_garde_ecriture = project

  def body_present
    errors.add(:body, :blank) if body.blank? || body.to_plain_text.strip.empty?
  end

  def same_hub
    errors.add(:base, :foreign) if project && project.hub_id != hub_id
  end

  def academy_project
    errors.add(:project, :invalid) if project && !project.academy?
  end

  def attachments_size
    total = files.attachments.sum { |a| a.blob&.byte_size.to_i }
    errors.add(:files, :too_large, count: MAX_ATTACHMENTS_BYTES / 1.megabyte) if total > MAX_ATTACHMENTS_BYTES
  end
end
