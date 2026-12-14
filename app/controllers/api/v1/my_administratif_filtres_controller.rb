module Api
  module V1
    # v2 : la mémoire des filtres des Dépenses et des Recettes. Même stockage que
    # la v1 (`Administratio::MemoireFiltres`, la session du navigateur, par hub et
    # par liste) : un filtre posé d'un côté revient de l'autre.
    #
    # Même garde que les écrans (scope `administratio`) ; la mémoire du hub
    # courant seulement. Ne touche aucune donnée : ce n'est pas un geste « en son
    # nom », il reste permis pendant une prise d'identité (la session est celle
    # de l'administrateur qui regarde).
    class MyAdministratifFiltresController < Administratio::BaseController
      before_action :liste_connue!

      def show
        render json: { filtres: ::Administratio::MemoireFiltres.lire(request.session, current_hub, params[:liste]) }
      end

      # `filtres` : les paramètres d'adresse de la liste. Vide : on oublie.
      def update
        brut = params[:filtres]
        brut = brut.respond_to?(:to_unsafe_h) ? brut.to_unsafe_h : {}
        retenus = ::Administratio::MemoireFiltres.retenir(request.session, current_hub, params[:liste], brut)
        render json: { filtres: retenus }
      end

      private

      def liste_connue!
        render_error("not_found", :not_found) unless ::Administratio::MemoireFiltres::LISTES.include?(params[:liste])
      end
    end
  end
end
