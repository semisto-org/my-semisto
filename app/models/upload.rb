# ISC-150/151 — a single file stored in a Vault (or attached to a Document).
# A standard recordable: it inherits the shared spine (comments, boosts, trash,
# move/copy, public link, change log). The file itself lives in ActiveStorage;
# superseded files are kept as UploadVersions so "See all versions" can list and
# re-download the history.
class Upload < ApplicationRecord
  include Recordable

  # Max blob size. Basecamp art. 1077: a file uploaded on its own ("Upload" tile)
  # is capped lower than one attached inside a Document.
  STANDALONE_MAX_BYTES = 5.gigabytes
  DOCUMENT_MAX_BYTES = 10.gigabytes

  WORD_TYPE = "application/vnd.openxmlformats-officedocument.wordprocessingml.document".freeze
  WORD_EXTENSION = /\.docx\z/i
  # Past this delay a conversion is taken for lost, and can be asked again.
  PDF_CONVERSION_PATIENCE = 10.minutes

  has_one_attached :file
  # #816 — les NOTES d'un fichier, riches et éditables après coup. `caption` est
  # une ligne posée au téléversement (une légende) ; elle ne permet ni de coller
  # un lien, ni d'écrire les trois phrases qui disent d'où vient ce plan et ce
  # qu'il faut en faire. Le patron est celui des autres recordables (Document a
  # son `body`, Todo ses `notes`) — pas une invention locale.
  has_rich_text :notes
  # ISC-151 — version history. Newest first so "See all versions" reads top-down.
  has_many :upload_versions, -> { order(created_at: :desc) },
           inverse_of: :upload, dependent: :destroy
  # #1259 (ISC-1300/D4) — les transcriptions serveur de ce fichier, la plus
  # récente en tête. Il peut y en avoir PLUSIEURS : retranscrire crée un second
  # document, jamais un écrasement du premier.
  # L'`id` départage les ex æquo, et ce n'est pas décoratif : deux passes
  # lancées dans la même seconde portent le même `created_at`, et « la plus
  # récente » devenait alors un tirage au sort — mesuré au banc.
  has_many :transcriptions, -> { order(created_at: :desc, id: :desc) },
           class_name: "UploadTranscription", inverse_of: :upload, dependent: :destroy

  validate :file_within_size_limit

  # ISC-150 — true when this upload is a file attached inside a Document (10 GB cap),
  # as opposed to a standalone file dropped in a Vault (5 GB cap).
  def attached_to_document?
    recording&.parent&.recordable_type == "Document"
  end

  def max_file_bytes
    attached_to_document? ? DOCUMENT_MAX_BYTES : STANDALONE_MAX_BYTES
  end

  # #1259 (ISC-1293) — « y a-t-il une piste sonore à transcrire ? ». La question
  # se pose sur le type MIME du blob et nulle part ailleurs : c'est ce que
  # l'écran lit pour proposer l'action, ce que le modèle vérifie avant de mettre
  # un job en file, et ce que l'API traduit en 422. Une seule réponse, trois
  # portes.
  #
  # Un fichier attaché DANS un document est hors périmètre (déclaré dans
  # l'issue) : la transcription se lance depuis la page d'un fichier du coffre.
  def transcribable_media?
    return false unless file.attached?
    return false if attached_to_document?

    type = file.blob&.content_type.to_s
    UploadTranscription::MEDIA_PREFIXES.any? { |prefixe| type.start_with?(prefixe) }
  end

  # ISC-151 — "Replace with a new version". Archive the current blob as an
  # UploadVersion (so the history survives), then swap in the new file. The
  # author is recorded for the change log / "uploaded by" attribution.
  def replace_with!(new_blob, author:)
    transaction do
      if file.attached?
        version = upload_versions.create!(author: author, filename: file.filename.to_s)
        version.file.attach(file.blob)
      end
      file.attach(new_blob)
      # What was said of the previous file's conversion no longer holds.
      assign_attributes(pdf_conversion_requested_at: nil, pdf_conversion_failed_at: nil)
      save!
    end
    self
  end

  # "Contrat.docx" → "Contrat.pdf"
  def self.pdf_name(name) = "#{name.to_s.sub(WORD_EXTENSION, "")}.pdf"

  def convertible_to_pdf?
    file.attached? && (file.blob.content_type == WORD_TYPE || file.blob.filename.to_s.match?(WORD_EXTENSION))
  end

  # The PDF takes the file's place, the .docx stays in the versions (UploadPdfConversionJob).
  def request_pdf_conversion!(author:)
    asked = with_lock do
      next false if pdf_conversion_state == "pending"

      update!(pdf_conversion_requested_at: Time.current, pdf_conversion_failed_at: nil)
      true
    end
    UploadPdfConversionJob.perform_later(self, file.blob, author) if asked
  end

  def pdf_conversion_state
    return "pending" if pdf_conversion_requested_at&.after?(PDF_CONVERSION_PATIENCE.ago)

    "failed" if pdf_conversion_failed_at || pdf_conversion_requested_at
  end

  private

  def file_within_size_limit
    return unless file.attached?

    byte_size = file.blob&.byte_size
    return if byte_size.nil?

    if byte_size > max_file_bytes
      errors.add(:file, :too_large, default: "is too large")
    end
  end
end
