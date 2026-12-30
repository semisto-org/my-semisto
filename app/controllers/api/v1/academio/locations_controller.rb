module Api
  module V1
    module Academio
      # Parité interface ↔ API (2026-10-05) — l'ADMINISTRATION des lieux de
      # formation du hub, jumelle de `::Academio::LocationsController`. La lecture
      # reste `GET /academio/locations` (`ReferentialsController`).
      #
      # Même garde que l'écran (grant `academio`), même liste de champs
      # (`TrainingLocation::EDITABLE_ATTRIBUTES`). Supprimer un lieu le DÉTACHE des
      # activités qui s'y tiennent (`dependent: :nullify`), comme à l'écran.
      #
      # `photos` (2026-12-30) is the whole list of the venue's photos, saved with
      # the rest or not at all; `POST …/:id/photos` adds one, from a phone.
      class LocationsController < BaseController
        include VenuePhotoUploads

        rescue_from(ApiDirectUpload::Refused) { |e| render_error(e.code, :unprocessable_content) }

        def create
          render json: { location: serialize(save(Current.hub.training_locations.new)) }, status: :created
        end

        def update
          render json: { location: serialize(save(find_location)) }
        end

        def add_photo
          location = find_location
          location.with_lock do
            current = location.photos.map { |p| ActionController::Parameters.new(id: p.id, caption: p.caption) }
            save_photos!(location, current + [ params.permit(:image, :caption) ])
          end
          render json: { location: serialize(location) }, status: :created
        end

        def destroy
          find_location.destroy
          head :no_content
        end

        private

        def save(location)
          location.transaction do
            location.update!(location_params)
            save_photos!(location, params[:photos]) if params.key?(:photos)
          end
          location
        end

        def find_location = Current.hub.training_locations.find(params[:id])

        def location_params = params.permit(*TrainingLocation::EDITABLE_ATTRIBUTES)

        def serialize(location)
          {
            id: location.id, name: location.name, address: location.address,
            description: location.description, capacity: location.capacity,
            has_accommodation: location.has_accommodation,
            latitude: location.latitude, longitude: location.longitude,
            location_type: location.location_type, country: location.country,
            website_url: location.website_url, photo_gallery: location.photo_gallery,
            has_room: location.has_room, has_forest_garden: location.has_forest_garden,
            has_kitchen: location.has_kitchen, has_public_transport: location.has_public_transport,
            room_details: location.room_details, forest_garden_details: location.forest_garden_details,
            accommodation_details: location.accommodation_details, kitchen_details: location.kitchen_details,
            public_transport_details: location.public_transport_details,
            pricing: location.pricing, booking_contact: location.booking_contact,
            photos: location.photos.map { |p| { id: p.id, caption: p.caption } },
            compatible_training_type_ids: location.compatible_training_type_ids
          }
        end
      end
    end
  end
end
