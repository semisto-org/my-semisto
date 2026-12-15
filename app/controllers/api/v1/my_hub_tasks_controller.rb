# frozen_string_literal: true

module Api
  module V1
    # v2 : la section « Tâches » du collectif, hors projet. Comme la
    # Bibliothèque, elle vit dans le seau `Library` du hub et s'ouvre à TOUS les
    # membres actifs, sans restriction ; une tâche s'y assigne à n'importe
    # lequel d'entre eux (`Library#assignable_users`).
    #
    # Les lectures rendent la même forme que l'onglet Tâches d'un projet
    # (`TachesDuProjet`, `ProjectTodolistPage`, `ProjectTodoPage`, le seau en
    # guise de projet, `collectif: true`), si bien que les écrans React sont les
    # mêmes. Les gestes passent par les portes existantes de l'API (cocher,
    # ajouter, assigner, commenter, déplacer…) : `Recording.openable_by` y ouvre
    # le seau du hub aux membres actifs, et `ProjectWriteGuarded` y garde
    # l'écriture par `Library#writable_by?`.
    class MyHubTasksController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :exiger_membre_actif!
      rescue_from Bibliotheque::AccesRefuse, with: :render_acces_refuse

      # GET /my/hub_tasks/todoset
      def show
        taches = TachesDuProjet.new(Current.user, library, q: params[:q])
        noter_la_visite(taches.todoset)
        render json: { project_todoset: taches.as_json }
      end

      # PATCH /my/hub_tasks/todoset { listes_terminees_affichees } : le choix
      # d'affichage de la personne, comme l'onglet d'un projet.
      def update
        return render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused")) if impersonating?

        valeur = params[:listes_terminees_affichees]
        return render_error("invalid_value", :unprocessable_content, field: "listes_terminees_affichees") unless [ true, false, "true", "false", "1", "0" ].include?(valeur)

        todoset = library.ensure_todoset!(Current.user)
        affichees = [ true, "true", "1" ].include?(valeur)
        Current.user.remember_view_preference!("todoset:#{todoset.id}:completed_lists", affichees ? "1" : "0")
        render json: { project_todoset: { id: todoset.id, listes_terminees_affichees: affichees } }
      end

      # GET /my/hub_tasks/todolists/:id
      def todolist
        page = ProjectTodolistPage.new(Current.user, library, params[:id])
        noter_la_visite(page.liste_recording)
        render json: { project_todolist: page.as_json }
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      # GET /my/hub_tasks/todos/:id
      def todo
        page = ProjectTodoPage.new(Current.user, library, current_hub, params[:id])
        noter_la_visite(page.todo)
        render json: { project_todo: page.as_json }
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      # GET /my/hub_tasks/todos/:id/destinations : où ranger la tâche. Les
      # listes de la section d'abord, puis celles des projets où j'écris.
      def destinations
        page = ProjectTodoPage.new(Current.user, library, current_hub, params[:id])
        listes = TodoDestinations.new(Current.user, current_hub)
        render json: { destinations: { move: TodoDestinations.serialize(listes.lists(exclude: page.todo.parent_id)),
                                       copy: TodoDestinations.serialize(listes.lists) } }
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      # POST /my/hub_tasks/import { recording_id, destination_id? } : sortir une
      # liste (avec ses groupes, tâches et commentaires) ou une tâche d'un
      # projet et la ranger dans la section. Plus rien ne la relie au projet.
      def import
        source = Recording.openable_by(Current.user, current_hub)
                          .where(bucket_type: "Project", recordable_type: Recording::HUB_TASKS_MIGRATABLE_TYPES)
                          .where.not(status: "trashed")
                          .find(params.require(:recording_id))
        destination = destination_param
        source.move_to_hub_tasks!(library, actor: Current.user, destination: destination)
        render json: { item: { id: source.id, type: source.recordable_type.underscore, title: source.title,
                               parent_id: source.reload.parent_id } }
      rescue ActiveRecord::RecordNotFound
        render_not_found
      rescue ArgumentError => e
        render_error("import_refused", :unprocessable_content, message: e.message)
      rescue Project::ReadOnlyAccess
        render_error("read_only_project", :forbidden)
      end

      private

      def library
        @library ||= Library.ensure_for!(current_hub, creator: Current.user) || raise(ActiveRecord::RecordNotFound)
      end

      def destination_param
        return nil if params[:destination_id].blank?

        Recording.where(bucket: library, recordable_type: Recording::TODO_CONTAINER_TYPES).active.find(params[:destination_id])
      end

      def exiger_membre_actif!
        return if Bibliotheque.membre_actif?(Current.user, current_hub)

        render_error("hub_tasks_forbidden", :forbidden)
      end

      def render_acces_refuse
        render_error("hub_tasks_forbidden", :forbidden)
      end

      # Comme l'onglet d'un projet : ouvrir compte comme une visite.
      def noter_la_visite(recording)
        RecordingVisit.touch_visit(user: Current.user, recording: recording) if recording
      rescue StandardError
        nil
      end
    end
  end
end
