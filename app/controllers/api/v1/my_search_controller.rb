module Api
  module V1
    # v2 : la recherche de l'app web, tous mes hubs fusionnés
    # (`RecherchePersonnelle`). Même index et même portée que l'écran v1, hub
    # par hub ; `q` vide rend une liste vide (l'écran affiche alors un conseil).
    class MySearchController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        recherche = RecherchePersonnelle.new(Current.user, q: params[:q], outil: params[:outil],
                                                           tri: params[:tri], periode: params[:periode])
        render json: { my_search: recherche.as_json }
      end
    end
  end
end
