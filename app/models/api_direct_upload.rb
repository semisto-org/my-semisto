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
  PROJECT_UPLOAD_PURPOSE = "project_upload".freeze
  # Un envoi réservé POUR un usage précis peut porter plus : un document de
  # formation (le dépôt du formateur, ≤ 200 Mo comme la v1). Le blob garde son
  # usage, et ne s'attache qu'à lui (`blob_for!`), jamais à une pièce bornée à 100 Mo.
  #
  # `project_upload` : un fichier de coffre de projet (envoi neuf ou nouvelle
  # version, `Upload#replace_with!`), au plafond de la v1 (`Upload::STANDALONE_MAX_BYTES`,
  # 5 Go). Réservé à l'ÉQUIPE : il n'est pas dans `MEMBER_PURPOSES`, une session du
  # portail reçoit 422 `invalid_purpose`. Il ne s'attache qu'à un `Upload`
  # (`MyProjectUploadsController`), jamais à une autre pièce.
  PURPOSES = {
    "training_document" => TrainingDocument::MAX_FILE_BYTES,
    PROJECT_UPLOAD_PURPOSE => Upload::STANDALONE_MAX_BYTES,
    # A photo of an Academy venue (2026-12-30): the team only.
    "venue_photo" => TrainingLocationPhoto::MAX_BYTES
  }.freeze

  # Les usages qu'une session du PORTAIL (un membre, souvent sans `User`) peut
  # réserver : un envoi par usage réel de l'espace membre, jamais « tout usage ».
  # Même borne que pour l'équipe (`MAX_BYTES`) ; la borne propre à chaque écran
  # (image, 15 Mo de justificatif…) se relit à l'attache, comme pour l'équipe.
  # Un blob réservé pour l'un d'eux ne s'attache qu'à cet usage.
  #
  # `training_document` : le dépôt d'un FORMATEUR (≤ 200 Mo comme la v1, `PURPOSES`). Un
  # formateur « portail seul » (sans `User`) y a droit ; le fichier ne s'attache qu'à
  # `POST /my/activities/:id/documents`, qui exige de plus d'être formateur de CETTE
  # activité (`ActivityRights#can_upload?`). `project_upload` reste réservé à l'équipe.
  #
  # `notebook_pdf` : le PDF mis en forme que publie l'atelier des carnets (`NotebookWorkshopController#publish`
  # de la v1). Seul le membre que la v1 laisse publier le réserve (un admin d'un hub ou un graphiste) ;
  # le fichier ne s'attache qu'à `PATCH /my/notebooks/workshop/:id/publish`, qui exige de plus
  # le rôle de graphiste sur CE carnet.
  MEMBER_PURPOSES = %w[member_avatar marketplace_photo mission_update_photo mission_photo expense_receipt notebook_manuscript training_document notebook_pdf].freeze

  # La clé de métadonnées qui prouve qu'un blob a été réservé par `reserve!`
  # (cadence, plafond, propriétaire). Le point d'entrée natif d'ActiveStorage
  # (`/rails/active_storage/direct_uploads`) la retire de ce que dit le client :
  # voir `config/initializers/active_storage_direct_uploads.rb`.
  MARKER = "api_upload".freeze

  # Combien de réservations un membre fait en 10 minutes avant le refus 429
  # (voir `DirectUploadsController`) : un téléversement d'écran en fait quelques-unes.
  MEMBER_RESERVATIONS_PER_WINDOW = 30

  # Le magasin du limiteur : le cache du Rails, sauf si un test lui en pose un.
  module Cadence
    class << self
      attr_accessor :backend

      def increment(...) = (backend || Rails.cache).increment(...)
    end
  end

  def self.max_bytes(purpose = nil)
    return MAX_BYTES if purpose.blank?
    PURPOSES.fetch(purpose.to_s, MAX_BYTES)
  end

  # Combien de temps un envoi réservé mais jamais rattaché (formulaire abandonné, onglet
  # fermé) est gardé avant le nettoyage. Largement au-delà de la durée d'un formulaire.
  UNATTACHED_RETENTION = 3.days

  # Le nettoyage (`ApiDirectUploadPurgeJob`) : les blobs réservés par `reserve!` (clé de
  # premier niveau `MARKER`) qui n'ont JAMAIS été rattachés, plus vieux que
  # `UNATTACHED_RETENTION`. Jamais touchés : un blob d'ailleurs (sans marqueur à la racine),
  # un blob qui a porté une pièce (le crochet `ApiDirectUpload.stamp_attached!` y pose
  # `attached`, car un justificatif détaché d'une dépense est gardé exprès et relu par le
  # journal), ni un blob cité par le journal comptable (`finance_audit_events`).
  # Rend le nombre de blobs supprimés.
  def self.purge_unattached!(older_than: UNATTACHED_RETENTION)
    purged = 0
    ActiveStorage::Blob.unattached
                       .where("active_storage_blobs.created_at < ?", older_than.ago)
                       .where("jsonb_exists(active_storage_blobs.metadata::jsonb, ?)", MARKER)
                       .find_each do |blob|
      marker = blob.metadata[MARKER]
      next unless marker.is_a?(Hash)
      next if marker["attached"]
      next if cited_by_finance_journal?(blob)
      blob.purge
      purged += 1
    end
    purged
  end

  # Au premier rattachement : le blob réservé par l'API garde la trace qu'il a servi.
  def self.stamp_attached!(blob)
    marker = blob&.metadata&.dig(MARKER)
    return unless marker.is_a?(Hash) && !marker["attached"]
    blob.update_columns(metadata: blob.metadata.merge(MARKER => marker.merge("attached" => true)))
  end

  # Un blob cité (instantané ou changeset `documents`) par le journal des pièces.
  def self.cited_by_finance_journal?(blob)
    probe = { "documents" => [ { "blob_id" => blob.id } ] }.to_json
    FinanceAuditEvent.where("snapshot @> ?::jsonb OR changeset @> ?::jsonb", probe, probe).exists?
  end

  class Refused < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super(code)
    end
  end

  # `user` : la personne d'une session d'équipe ou d'un jeton. Sans `User` (session
  # du portail), `member` : le blob est réservé au nom du MEMBRE, et seulement pour
  # un usage de `MEMBER_PURPOSES` (obligatoire).
  def self.reserve!(user: nil, hub:, filename:, byte_size:, checksum:, content_type:, purpose: nil, member: nil)
    raise Refused, "invalid_upload" if user.nil? && member.nil?
    byte_size = Integer(byte_size.to_s, exception: false)
    raise Refused, "invalid_upload" if filename.blank? || checksum.blank? || byte_size.nil? || byte_size <= 0
    allowed = user ? PURPOSES.keys + MEMBER_PURPOSES : MEMBER_PURPOSES
    raise Refused, "invalid_purpose" if (purpose.blank? && user.nil?) || (purpose.present? && !allowed.include?(purpose.to_s))
    raise Refused, "too_large" if byte_size > max_bytes(purpose)
    # Le dépôt d'un formateur : seul un membre qui forme au moins une activité de CE hub
    # le réserve (même définition que `ActivityRights#granted?`, `TrainerActivities`).
    if user.nil? && purpose.to_s == "training_document" && !trains_in_hub?(member, hub)
      raise Refused, "invalid_purpose"
    end

    raise Refused, "invalid_purpose" if user.nil? && purpose.to_s == "notebook_pdf" && !publishes_notebooks?(member)

    if user
      raise Refused, "invalid_upload" if hub.nil?
      owner = { "user_id" => user.id, "hub_id" => hub.id }
    else
      # Un membre n'a pas forcément d'adhésion (porteur de jardin) : le hub peut être nil.
      owner = { "member_id" => member.id, "hub_id" => hub&.id }
    end
    owner["purpose"] = purpose.to_s if purpose.present?

    ActiveStorage::Blob.create_before_direct_upload!(
      filename: filename.to_s, byte_size: byte_size, checksum: checksum.to_s,
      content_type: bare_type(content_type) || Marcel::MimeType.for(name: filename.to_s),
      metadata: { MARKER => owner }
    )
  end

  # Bytes the server already holds, kept for this person as if they had sent them.
  def self.store!(bytes, user:, hub:, filename:, content_type:)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename: filename, content_type: bare_type(content_type), metadata: { MARKER => { "user_id" => user.id, "hub_id" => hub.id } })
  end

  # Le type sans ses paramètres : Chrome annonce une note vocale `audio/webm;codecs=opus`,
  # et le service Disk compare le type réservé au type NU du PUT. Gardé tel quel, il
  # faisait refuser (422) les octets de toute note vocale.
  def self.bare_type(content_type) = content_type.to_s.split(";").first.to_s.strip.presence

  # Qui peut publier un PDF d'atelier : un admin d'un hub ou un graphiste de l'équipe des carnets
  # (la règle que la v1 posait à « Publier », `can?(:designer)` de l'atelier).
  def self.publishes_notebooks?(member)
    return false if member.nil?
    NotebookTeamMember.admin_hub_ids(member).any? || NotebookTeamMember.designers.exists?(member: member)
  end

  def self.trains_in_hub?(member, hub)
    return false if member.nil? || hub.nil?
    MySemisto::TrainerActivities.for(member).relation.where(hub_id: hub.id).exists?
  end

  # Le type des OCTETS d'un blob (les 4 premiers Ko), jamais celui que le client
  # a annoncé ni celui du nom : Marcel lit les signatures de fichier.
  def self.sniffed_type(blob)
    Marcel::MimeType.for(StringIO.new(blob.service.download_chunk(blob.key, 0...4096)))
  end

  # Le blob d'un `signed_id` reçu par l'API — réservé par CETTE personne pour CE
  # hub, et dont les octets sont bien arrivés. Sinon un refus nommé.
  # `purpose` : l'usage de la pièce qui reçoit le fichier. Un blob réservé pour
  # un usage ne s'attache qu'à cet usage ; un blob ordinaire s'attache partout.
  #
  # Une session du portail n'a pas de `User` : elle réclame par `member:` les
  # blobs réservés par CE membre (`member_id`), jamais ceux d'un `User`, et
  # un blob de membre ne s'attache à la requête d'aucun `User`. Refus nommé,
  # jamais une erreur.
  def self.blob_for!(signed_id, user: nil, hub:, purpose: nil, member: nil)
    raise Refused, "invalid_signed_id" if user.nil? && member.nil?
    raise Refused, "invalid_signed_id" if user && hub.nil?

    blob = ActiveStorage::Blob.find_signed(signed_id.to_s)
    owner = blob&.metadata&.dig(MARKER)
    raise Refused, "invalid_signed_id" unless owner
    mine = user ? owner["user_id"] == user.id : owner["member_id"] == member.id
    raise Refused, "invalid_signed_id" unless mine && owner["hub_id"] == hub&.id
    # Sans `User`, le blob DOIT porter un usage, et c'est celui de la pièce.
    raise Refused, "invalid_signed_id" if user.nil? && owner["purpose"].blank?
    raise Refused, "invalid_signed_id" if owner["purpose"].present? && owner["purpose"] != purpose.to_s
    raise Refused, "upload_incomplete" unless blob.service.exist?(blob.key)
    blob
  end
end
