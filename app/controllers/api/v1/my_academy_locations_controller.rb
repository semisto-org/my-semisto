module Api
  module V1
    # v2 : Réglages › Lieux de l'Academy (`/app/academy/directory/venues`), la liste
    # de `::Academio::LocationsController#index` : les lieux de formation du hub
    # courant, par nom, et la fiche d'un lieu (`#edit`). Les écritures passent
    # par les portes existantes : `POST`, `PATCH` et `DELETE
    # /api/v1/academio/locations`. Un lieu d'un autre hub n'existe pas : 404.
    class MyAcademyLocationsController < Academio::BaseController
      def index
        render json: AcademyPlacesResource.new({ locations: Current.hub.training_locations.order(:name).to_a }).serialize
      end

      RecordView = Data.define(:location, :types, :attached_sessions)

      # `::Academio::LocationsController#edit` : le décompte de la confirmation
      # de suppression est le sien (les sessions actives du hub qui s'y tiennent).
      def show
        venue = Current.hub.training_locations.find(params[:id])
        attached = Current.hub.projects.active
                            .where(kind: "academy", is_template: false, training_location_id: venue.id).count
        render json: AcademyVenueResource.new(RecordView.new(venue, Current.hub.training_types.order(:name).to_a, attached)).serialize
      end
    end
  end
end
