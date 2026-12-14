# Le point d'entrée NATIF d'ActiveStorage (`POST /rails/active_storage/direct_uploads`,
# encore utilisé par la v1, voir `vault_drop_controller.js`) recopie les
# `metadata` du client dans le blob (activestorage `blob.rb` ne filtre que
# analyzed / identified / composed). Un membre y fabriquerait un blob marqué
# `api_upload` {member_id, hub_id, purpose}, que `ApiDirectUpload.blob_for!`
# croirait réservé par l'API : sans la cadence ni le plafond de
# `POST /api/v1/direct_uploads`. Le marqueur ne peut venir que de `reserve!`.
module DirectUploadsSansMarqueur
  private

  def blob_args
    args = super
    metadata = args[:metadata]
    args[:metadata] = metadata.to_h.except(ApiDirectUpload::MARKER, ApiDirectUpload::MARKER.to_sym) if metadata.respond_to?(:to_h)
    args
  end
end

Rails.application.config.to_prepare do
  ActiveStorage::DirectUploadsController.prepend(DirectUploadsSansMarqueur)
end
