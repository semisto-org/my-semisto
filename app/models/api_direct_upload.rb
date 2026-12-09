# 2026-10-22 — envoyer un fichier par l'API sans multipart (demande de Michael :
# « ajoute à l'API l'envoi de fichiers »). Un client JSON — le MCP en tête, qui
# ne sait transporter que du JSON — ne pouvait joindre aucun justificatif.
#
# Le geste est l'envoi direct d'ActiveStorage, en deux temps :
#   1. `POST /api/v1/direct_uploads` réserve un blob et rend `upload_url` +
#      `headers` (le PUT des octets, sans jeton) et un `signed_id` ;
#   2. le `signed_id` se passe dans `documents` (ou `document`) d'une pièce.
#
# Le blob porte QUI l'a réservé et POUR QUEL HUB (`metadata["api_upload"]`) : un
# `signed_id` vu ailleurs (les URL de fichiers de l'app en portent un) ne s'attache
# donc à rien par l'API, et un fichier réservé par une personne ne voyage pas sous
# le jeton d'une autre.
class ApiDirectUpload
  MAX_BYTES = 100.megabytes
  # Un envoi réservé POUR un usage précis peut porter plus : un document de
  # formation (le dépôt du formateur, ≤ 200 Mo comme la v1). Le blob garde son
  # usage, et ne s'attache qu'à lui (`blob_for!`), jamais à une pièce bornée à 100 Mo.
  PURPOSES = { "training_document" => TrainingDocument::MAX_FILE_BYTES }.freeze

  def self.max_bytes(purpose = nil) = purpose.present? ? PURPOSES.fetch(purpose.to_s) : MAX_BYTES

  class Refused < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super(code)
    end
  end

  def self.reserve!(user:, hub:, filename:, byte_size:, checksum:, content_type:, purpose: nil)
    byte_size = Integer(byte_size.to_s, exception: false)
    raise Refused, "invalid_upload" if filename.blank? || checksum.blank? || byte_size.nil? || byte_size <= 0
    raise Refused, "invalid_purpose" if purpose.present? && !PURPOSES.key?(purpose.to_s)
    raise Refused, "too_large" if byte_size > max_bytes(purpose)

    owner = { "user_id" => user.id, "hub_id" => hub.id }
    owner["purpose"] = purpose.to_s if purpose.present?

    ActiveStorage::Blob.create_before_direct_upload!(
      filename: filename.to_s, byte_size: byte_size, checksum: checksum.to_s,
      content_type: content_type.presence || Marcel::MimeType.for(name: filename.to_s),
      metadata: { "api_upload" => owner }
    )
  end

  # Le blob d'un `signed_id` reçu par l'API — réservé par CETTE personne pour CE
  # hub, et dont les octets sont bien arrivés. Sinon un refus nommé.
  # `purpose` : l'usage de la pièce qui reçoit le fichier. Un blob réservé pour
  # un usage ne s'attache qu'à cet usage ; un blob ordinaire s'attache partout.
  def self.blob_for!(signed_id, user:, hub:, purpose: nil)
    # Une session du portail n'a pas de `User` (nil) : elle ne réserve pas
    # d'envoi direct et ne peut donc en réclamer aucun. Refus nommé, jamais une erreur.
    raise Refused, "invalid_signed_id" if user.nil? || hub.nil?

    blob = ActiveStorage::Blob.find_signed(signed_id.to_s)
    owner = blob&.metadata&.dig("api_upload")
    raise Refused, "invalid_signed_id" unless owner && owner["user_id"] == user.id && owner["hub_id"] == hub.id
    raise Refused, "invalid_signed_id" if owner["purpose"].present? && owner["purpose"] != purpose.to_s
    raise Refused, "upload_incomplete" unless blob.service.exist?(blob.key)
    blob
  end
end
