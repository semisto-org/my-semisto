module Api
  module V1
    # v2 : la page d'une liste de tâches (`ProjectTodolistPage`). Le projet se résout
    # comme l'onglet Tâches (dans un de mes hubs, puis `Project.openable_by`) ;
    # la liste doit être une liste ordinaire de son outil Tâches, sinon 404.
    # La réponse porte le `hub_id` du projet, que l'écran renvoie en X-Hub-Id
    # sur les gestes existants :
    #   · renommer, décrire : PATCH /todolists/:id { title, description } ;
    #   · cocher, ajouter : les mêmes portes que l'onglet Tâches ;
    #   · archiver, restaurer, commenter, suivre : la spine (/recordings/:id/…).
    class MyProjectTodolistsController < BaseController
      def show
        project = TachesDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = project.hub
        require_scope!(:projecto)
        return if performed?

        page = ProjectTodolistPage.new(Current.user, project, params[:id])
        noter_la_visite(page.liste_recording)
        render json: { project_todolist: page.as_json }
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      private

      # Comme `todolists#show` : ouvrir la liste compte comme une visite.
      def noter_la_visite(list)
        RecordingVisit.touch_visit(user: Current.user, recording: list)
      rescue StandardError
        nil
      end
    end
  end
end
