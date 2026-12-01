module Api
  module V1
    # v2 : l'onglet « Tâches » d'un projet (`TachesDuProjet`). Le projet se
    # résout dans n'importe lequel de mes hubs, comme les autres vues de la
    # couche perso ; la réponse porte son `hub_id`, que l'écran renvoie en
    # X-Hub-Id sur les gestes existants :
    #   · cocher : PATCH /recordings/:id { completed } ;
    #   · ajouter : POST /todolists/:id/todos (liste ou groupe),
    #               POST /todosets/:id/todos (tâche libre).
    class MyProjectTodosetsController < BaseController
      def show
        projet = TachesDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = projet.hub
        require_scope!(:projecto)
        return if performed?

        taches = TachesDuProjet.new(Current.user, projet)
        noter_la_visite(taches.todoset)
        render json: { project_todoset: taches.as_json }
      end

      private

      # Comme `todosets#show` (`note_visit`) : ouvrir l'onglet compte comme une
      # visite, ce qui éteint le point « nouveau » de la liste des projets.
      def noter_la_visite(todoset)
        RecordingVisit.touch_visit(user: Current.user, recording: todoset) if todoset
      rescue StandardError
        nil
      end
    end
  end
end
