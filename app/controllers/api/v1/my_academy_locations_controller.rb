module Api
  module V1
    # v2 : Réglages › Lieux de l'Academy (`/app/academy/reglages/lieux`), la liste
    # de `::Academio::LocationsController#index` : les lieux de formation du hub
    # courant, par nom. L'ajout passe par `POST /api/v1/academio/locations` ; la
    # fiche complète d'un lieu reste l'écran v1.
    class MyAcademyLocationsController < Academio::BaseController
      def index
        render json: AcademyLieuxResource.new({ lieux: Current.hub.training_locations.order(:name).to_a }).serialize
      end
    end
  end
end
