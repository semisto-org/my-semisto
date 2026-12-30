module Api
  module V1
    # The photos of a venue arrive by `signed_id` (`POST /direct_uploads`, purpose
    # `venue_photo`): each one must have been reserved by this person, for this
    # hub and this purpose, and its bytes must be an image whatever the client
    # says. A photo already on THIS venue is named by its `id`.
    module VenuePhotoUploads
      PURPOSE = "venue_photo".freeze

      private

      # `photos` is the whole list, in order: [{ id | image, caption }]. A photo
      # left out is removed. Runs inside the caller's transaction.
      def save_photos!(venue, rows)
        kept = venue.photos.to_a.index_by(&:id)
        rows = Array(rows).map { |r| r.permit(:id, :image, :caption) }
        raise ApiDirectUpload::Refused, "too_many_photos" if rows.size > TrainingLocationPhoto::MAX_PER_VENUE

        wanted = rows.each_with_index.map do |row, position|
          photo = row[:id].present? ? kept[row[:id].to_i] : venue.photos.new
          raise ActiveRecord::RecordNotFound unless photo

          photo.image.attach(venue_photo_blob!(row[:image])) if photo.new_record?
          photo.update!(caption: row[:caption].to_s.squish, position: position)
          photo
        end
        (kept.values - wanted).each(&:destroy!)
        venue.photos.reset
      end

      def venue_photo_blob!(signed_id)
        blob = ApiDirectUpload.blob_for!(signed_id, **upload_owner, hub: Current.hub, purpose: PURPOSE)
        raise ApiDirectUpload::Refused, "invalid_signed_id" if ActiveStorage::Attachment.exists?(blob_id: blob.id)

        sniffed = ApiDirectUpload.sniffed_type(blob)
        raise ApiDirectUpload::Refused, "not_an_image" unless TrainingLocationPhoto::TYPES.include?(sniffed)
        raise ApiDirectUpload::Refused, "too_large" if blob.byte_size > TrainingLocationPhoto::MAX_BYTES

        blob.update!(content_type: sniffed) if blob.content_type != sniffed
        blob
      end
    end
  end
end
