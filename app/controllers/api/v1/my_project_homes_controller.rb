module Api
  module V1
    # v2 : la page d'accueil d'un projet (`AccueilDuProjet`). Le projet se
    # résout dans SON hub, qui doit être l'un des miens, parmi
    # `Project.openable_by` de ce hub (la porte de `projects#show`) : un hub
    # dont je ne suis pas membre, une session Academy fermée, la corbeille ou un
    # gabarit répondent 404, comme un projet absent.
    class MyProjectHomesController < BaseController
      def show
        projet = AccueilDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = projet.hub
        require_scope!(:projecto)
        return if performed?

        accueil = AccueilDuProjet.new(Current.user, projet)
        noter_la_visite(projet) unless accueil.read_only
        render json: { project_home: accueil.as_json }
      end

      private

      # Comme `projects#show` : la visite d'un membre nourrit « Récemment
      # visités » et éteint le point « nouveau » de la liste des projets. Pas de
      # trace pour un lecteur (#1170).
      def noter_la_visite(projet)
        ProjectVisit.touch_visit(user: Current.user, project: projet)
      rescue StandardError
        nil
      end
    end
  end
end
