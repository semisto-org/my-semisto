# ISC-244.1 / ISC-266 — document de formation d'une activité Academy.
#
# TrainingDocument est un RECORDABLE project-scopé (« Tout est un Recording ») :
# son Recording porte le bucket (le projet `kind: academy`). Il hérite donc, PAR
# CONSTRUCTION, de toute la couche spine — commentaires, corbeille (soft-delete),
# activité, recherche ET API polymorphe — sans aucune architecture parallèle. La
# suppression = `recording.trash!` (corbeille du spine), jamais un `deleted_at`
# propre.
#
# Champs (parité legacy `academy/training_document`) :
#   - `name`             : requis (nom affiché ; à défaut le nom du fichier).
#   - `schedule_entry_id`: lien de session OPTIONNEL (nil = document « Général »).
#   - `uploaded_by`      : « team » (équipe) ou « trainer » (formateur), défaut « team ».
#   - `uploaded_at`      : requis ; tri de lecture `uploaded_at desc`.
#   - `file`             : ActiveStorage, ≤ 200 Mo (constante partagée client/serveur).
class TrainingDocument < ApplicationRecord
  include Recordable

  UPLOADED_BY = %w[team trainer].freeze
  # Limite partagée client (JS) ET serveur — un dépôt ne doit jamais dépendre du
  # seul contrôle navigateur (mémoire « spine invariants »).
  MAX_FILE_BYTES = 200.megabytes

  # Session Academy rattachée (le calendrier de l'activité est un ScheduleEntry).
  # Optionnel : nil = document général de l'activité.
  belongs_to :schedule_entry, optional: true

  has_one_attached :file

  validates :name, presence: true
  validates :uploaded_by, inclusion: { in: UPLOADED_BY }
  validates :uploaded_at, presence: true
  validate :session_belongs_to_activity
  validate :file_within_size_limit

  # Renommer. Le nom vit à DEUX endroits par construction de la spine — sur le
  # recordable (ce que lit le portail) et sur le titre du recording (ce que lit
  # la recherche, l'activité, la corbeille). Les deux bougent ensemble, sinon on
  # renomme un document qui reste introuvable sous son ancien nom. Rend false
  # quand le nom est vide. Partagé par l'écran et l'API.
  def rename!(new_name)
    name = new_name.to_s.strip
    return false if name.blank?

    transaction do
      update!(name: name)
      recording.update!(title: name)
    end
    true
  end

  private

  # Enforcement AU NIVEAU MODÈLE (pas seulement contrôleur) : une session rattachée
  # DOIT vivre dans le même bucket (la même activité) que le document. Empêche, y
  # compris via l'API polymorphe, de lier un document à la session d'une AUTRE
  # activité (AC-9).
  def session_belongs_to_activity
    return if schedule_entry_id.blank?

    bucket_id = recording&.bucket_id
    return if bucket_id.nil? # composé plus tard : rien à vérifier encore

    session_bucket = Recording.where(recordable_type: "ScheduleEntry", recordable_id: schedule_entry_id).pick(:bucket_id)
    errors.add(:schedule_entry, :cross_activity) unless session_bucket == bucket_id
  end

  def file_within_size_limit
    return unless file.attached?

    byte_size = file.blob&.byte_size
    errors.add(:file, :too_large) if byte_size && byte_size > MAX_FILE_BYTES
  end
end
