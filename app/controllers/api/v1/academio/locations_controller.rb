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
      class LocationsController < BaseController
        def create
          location = Current.hub.training_locations.create!(location_params)
          render json: { location: serialize(location) }, status: :created
        end

        def update
          location = find_location
          location.update!(location_params)
          render json: { location: serialize(location) }
        end

        def destroy
          find_location.destroy
          head :no_content
        end

        private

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
            compatible_training_type_ids: location.compatible_training_type_ids
          }
        end
      end
    end
  end
end
