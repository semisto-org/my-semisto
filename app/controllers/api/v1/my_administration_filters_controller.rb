module Api
  module V1
    # v2 : la mémoire des filtres des Dépenses et des Recettes. Même stockage que
    # la v1 (`Administratio::FilterMemory`, la session du navigateur, par hub et
    # par liste) : un filtre posé d'un côté revient de l'autre.
    #
    # Même garde que les écrans (scope `administratio`) ; la mémoire du hub
    # courant seulement. Ne touche aucune donnée : ce n'est pas un geste « en son
    # nom », il reste permis pendant une prise d'identité (la session est celle
    # de l'administrateur qui regarde).
    class MyAdministrationFiltersController < Administratio::BaseController
      before_action :known_list!

      def show
        render json: { filtres: ::Administratio::FilterMemory.read(request.session, current_hub, params[:liste]) }
      end

      # `filtres` : les paramètres d'adresse de la liste. Vide : on oublie.
      def update
        raw = params[:filtres]
        raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : {}
        retained = ::Administratio::FilterMemory.retain(request.session, current_hub, params[:liste], raw)
        render json: { filtres: retained }
      end

      private

      def known_list!
        render_error("not_found", :not_found) unless ::Administratio::FilterMemory::LISTS.include?(params[:liste])
      end
    end
  end
end
