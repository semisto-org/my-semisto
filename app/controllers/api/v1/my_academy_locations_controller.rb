module Api
  module V1
    # v2 : Réglages › Lieux de l'Academy (`/app/academy/directory/venues`), la liste
    # de `::Academio::LocationsController#index` : les lieux de formation du hub
    # courant, par nom, et la fiche d'un lieu (`#edit`). Les écritures passent
    # par les portes existantes : `POST`, `PATCH` et `DELETE
    # /api/v1/academio/locations`. Un lieu d'un autre hub n'existe pas : 404.
    class MyAcademyLocationsController < Academio::BaseController
      def index
        render json: AcademyLieuxResource.new({ lieux: Current.hub.training_locations.order(:name).to_a }).serialize
      end

      Fiche = Data.define(:lieu, :types, :sessions_rattachees)

      # `::Academio::LocationsController#edit` : le décompte de la confirmation
      # de suppression est le sien (les sessions actives du hub qui s'y tiennent).
      def show
        lieu = Current.hub.training_locations.find(params[:id])
        rattachees = Current.hub.projects.active
                            .where(kind: "academy", is_template: false, training_location_id: lieu.id).count
        render json: AcademyLieuResource.new(Fiche.new(lieu, Current.hub.training_types.order(:name).to_a, rattachees)).serialize
      end
    end
  end
end
