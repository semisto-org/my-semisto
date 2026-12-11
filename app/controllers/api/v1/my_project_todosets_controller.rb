module Api
  module V1
    # v2 : l'onglet « Tâches » d'un projet (`TachesDuProjet`). Le projet se
    # résout dans n'importe lequel de mes hubs, comme les autres vues de la
    # couche perso ; la réponse porte son `hub_id`, que l'écran renvoie en
    # X-Hub-Id sur les gestes existants :
    #   · cocher : PATCH /recordings/:id { completed } ;
    #   · ajouter : POST /todolists/:id/todos (liste ou groupe),
    #               POST /todosets/:id/todos (tâche libre) ;
    #   · « Filtrer… » : `?q=` (le titre ET le corps, accents ignorés ; une liste au titre trouvé reste entière) ;
    #   · gestes groupés (v1 #791) : POST /todosets/:id/todos/bulk ; « Me notifier… » : POST/DELETE /recordings/:id/subscription ;
    #   · « Afficher les listes terminées » : PATCH …/todoset { listes_terminees_affichees },
    #     le choix retenu par personne et par outil (#792, clé fixée côté serveur).
    class MyProjectTodosetsController < BaseController
      def show
        projet = TachesDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = projet.hub
        require_scope!(:projecto)
        return if performed?

        taches = TachesDuProjet.new(Current.user, projet, q: params[:q])
        noter_la_visite(taches.todoset)
        render json: { project_todoset: taches.as_json }
      end

      # PATCH /my/projects/:project_id/todoset : retient, pour la personne, d'afficher
      # ou non les listes terminées de cet outil (la clé `todoset:<id>:completed_lists`
      # de l'écran v1). Un choix d'affichage : un lecteur le fait aussi. Refusé pendant
      # une prise d'identité (il s'écrirait sur la fiche de la personne incarnée).
      def update
        projet = TachesDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = projet.hub
        require_scope!(:projecto)
        return if performed?
        return render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused")) if impersonating?

        todoset = TachesDuProjet.new(Current.user, projet).todoset or return render_not_found
        valeur = params[:listes_terminees_affichees]
        return render_error("invalid_value", :unprocessable_content, field: "listes_terminees_affichees") unless [ true, false, "true", "false", "1", "0" ].include?(valeur)

        affichees = [ true, "true", "1" ].include?(valeur)
        Current.user.remember_view_preference!("todoset:#{todoset.id}:completed_lists", affichees ? "1" : "0")
        render json: { project_todoset: { id: todoset.id, listes_terminees_affichees: affichees } }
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
