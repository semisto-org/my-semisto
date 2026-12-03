# LE DÉPÔT D'UN DOCUMENT DE FORMATION — une seule implémentation, deux portes.
#
# Un `TrainingDocument` naît de deux endroits : le portail My Semisto, où un
# FORMATEUR pose ses supports (`MySemisto::DocumentDeposit`), et la sous-page
# « Documents » de l'outil Formation, où l'ÉQUIPE pose les siens
# (`TrainingDocumentsController`). Le geste est le même — un lot de fichiers,
# une cible (« Général » ou une séance), un nom facultatif, une composition dans
# la spine. Deux implémentations du même geste divergeraient au premier
# changement (une limite qui bouge d'un côté, une validation ajoutée de
# l'autre) ; il n'y en a donc qu'une, ici, et les portes n'apportent que ce qui
# leur est propre.
#
# Ce qui appartient au CŒUR (cette classe) : les règles du dépôt — au moins un
# fichier, ≤ `TrainingDocument::MAX_FILE_BYTES` par fichier, une séance qui
# appartient bien à CETTE activité, le nom par défaut, la composition
# `Recording.compose!` (bucket = le projet), et la compression des PDF, qui
# regarde le fichier et non celui qui l'a posé.
#
# Ce qui appartient à une PORTE (sous-classe) : `uploaded_by`, le registre de
# langue des messages (`message_scope`) et ses effets propres — la notification
# Slack du portail nomme le membre et pointe une URL de portail : elle n'a aucun
# sens pour un dépôt interne, où l'équipe sait déjà ce qu'elle vient de faire.
class TrainingDocumentDeposit
  Result = Struct.new(:ok, :error_message, :count, :documents, keyword_init: true) do
    def ok? = ok
  end

  def self.call(...) = new(...).call

  # `uploader` : le User créateur des recordings (la spine exige un User).
  def initialize(activity:, uploader:, files:, session_id: nil, name: nil)
    @activity   = activity
    @uploader   = uploader
    @files      = Array(files).reject(&:blank?)
    @session_id = session_id.presence
    @name       = name.to_s.strip
  end

  def call
    return failure(msg(:no_file)) if @files.empty?

    session = resolve_session
    return failure(msg(:invalid_session)) if @session_id && session.nil?

    if (too_big = @files.find { |f| size_of(f) > TrainingDocument::MAX_FILE_BYTES })
      return failure(msg(:too_large, name: filename_of(too_big)))
    end

    documents = ActiveRecord::Base.transaction do
      @files.map { |file| compose_document(file, session) }
    end

    enqueue_effects(documents, session)
    Result.new(ok: true, count: documents.size, documents: documents)
  end

  private

  # « équipe » par défaut : le cœur sert d'abord l'app interne, et le portail
  # dit explicitement « formateur ».
  def uploaded_by = "team"

  # Le registre de langue des messages d'erreur. Le portail garde le sien
  # (vouvoiement, parité legacy) ; l'interne tutoie comme le reste de l'app.
  def message_scope = "training.documents"

  # La séance cible, si (et seulement si) elle est une séance de cette activité.
  # Résolue par le bucket : une séance d'une AUTRE activité renvoie nil → erreur.
  def resolve_session
    return nil if @session_id.nil?

    Recording.active
             .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id, recordable_id: @session_id)
             .first&.recordable
  end

  def compose_document(file, session)
    document = TrainingDocument.new(
      name: @name.presence || filename_of(file),
      schedule_entry_id: session&.id,
      uploaded_by: uploaded_by,
      uploaded_at: Time.current
    )
    document.file.attach(file)
    Recording.compose!(bucket: @activity, creator: @uploader, recordable: document, title: document.name)
    document
  end

  # Un job de compression par PDF déposé (jamais pour un non-PDF). Il regarde le
  # FICHIER : il vaut donc pour les deux portes.
  def enqueue_effects(documents, _session)
    documents.each do |document|
      PdfCompressionJob.perform_later(document.id) if document.file.blob&.content_type == "application/pdf"
    end
  end

  # Un fichier arrive de deux façons : un envoi de formulaire (l'écran v1, le
  # portail) ou un blob déjà envoyé (l'API, par `POST /direct_uploads` puis
  # `ApiDirectUpload.blob_for!`). Les deux s'attachent pareil ; seuls leur
  # taille et leur nom se lisent autrement.
  def size_of(file) = file.respond_to?(:byte_size) ? file.byte_size.to_i : file.size.to_i
  def filename_of(file) = file.respond_to?(:original_filename) ? file.original_filename : file.filename.to_s

  def failure(message) = Result.new(ok: false, error_message: message, count: 0, documents: [])

  def msg(key, **opts) = I18n.t("#{message_scope}.#{key}", **opts)
end
