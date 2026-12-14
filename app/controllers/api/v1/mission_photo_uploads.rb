module Api
  module V1
    # Les photos d'une mission arrivent par `signed_id` (`POST /direct_uploads`,
    # usage `mission_photo`). Le modèle (`Mission#sync_photo_rows`) attacherait
    # n'importe quel `signed_id` vu ailleurs : on résout donc chaque image ici,
    # AVANT `assign_rows`, par `ApiDirectUpload.blob_for!` (réservée par CETTE
    # personne, pour le hub de la mission, pour cet usage, octets arrivés), puis
    # on relit les octets (une photo est une image, quoi que le client annonce).
    #
    # Une photo déjà attachée à CETTE mission reste conservable : son `signed_id`
    # (ou son `id`) la désigne, elle n'est pas ré-attachée.
    module MissionPhotoUploads
      PURPOSE = "mission_photo".freeze

      private

      # Rend les lignes prêtes pour `assign_rows`, ou nil après avoir rendu le
      # refus (422, code nommé).
      def with_resolved_photos(mission, rows)
        return rows unless rows.key?(:photos)

        rows.merge(photos: resolve_photo_rows(mission, rows[:photos]))
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content)
        nil
      end

      def resolve_photo_rows(mission, list)
        list = list.to_unsafe_h if list.respond_to?(:to_unsafe_h)
        list = list.values if list.is_a?(Hash)
        existing = mission.persisted? ? mission.photos.select { _1.persisted? && _1.image.attached? } : []

        Array(list).filter_map do |row|
          row = row.to_unsafe_h if row.respond_to?(:to_unsafe_h)
          next unless row.is_a?(Hash)
          row = row.stringify_keys
          next row if row["id"].present? || row["image"].blank?

          signed_id = row["image"].to_s
          kept = existing.detect { _1.image.blob.id == ActiveStorage::Blob.find_signed(signed_id)&.id }
          next row.except("image").merge("id" => kept.id) if kept

          row.merge("image" => photo_blob!(signed_id, mission))
        end
      end

      def photo_blob!(signed_id, mission)
        blob = ApiDirectUpload.blob_for!(signed_id, **upload_owner, hub: mission.hub, purpose: PURPOSE)
        raise ApiDirectUpload::Refused, "invalid_signed_id" if ActiveStorage::Attachment.exists?(blob_id: blob.id)
        sniffed = ApiDirectUpload.sniffed_type(blob)
        raise ApiDirectUpload::Refused, "not_an_image" unless MissionPhoto::TYPES.include?(sniffed)
        blob.update!(content_type: sniffed) if blob.content_type != sniffed
        blob
      end
    end
  end
end
