module Api
  module V1
    # v2, l'accueil unique : cinq blocs (agir, semaine, projets, hub, toi),
    # tous hubs fusionnés. La règle de chaque bloc vit dans `Accueil::Personnel`.
    class HomeController < BaseController
      def show
        render json: { home: Accueil::Personnel.new(Current.user).as_json }
      end
    end
  end
end
