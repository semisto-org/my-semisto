# frozen_string_literal: true

module Api
  module V1
    # v2 : la section « Tâches » du collectif, hors projet. Comme la
    # Bibliothèque, elle vit dans le seau `Library` du hub et s'ouvre à TOUS les
    # membres actifs ; une tâche s'y assigne à n'importe lequel d'entre eux
    # (`Library#assignable_users`), sauf dans une liste réservée à des groupes
    # (`TodolistGroupGrant`), que seuls ses lecteurs voient et reçoivent.
    #
    # Les lectures rendent la même forme que l'onglet Tâches d'un projet
    # (`ProjectTasks`, `ProjectTodolistPage`, `ProjectTodoPage`, le seau en
    # guise de projet, `collective: true`), si bien que les écrans React sont les
    # mêmes. Les gestes passent par les portes existantes de l'API (cocher,
    # ajouter, assigner, commenter, déplacer…) : `Recording.openable_by` y ouvre
    # le seau du hub aux membres actifs, et `ProjectWriteGuarded` y garde
    # l'écriture par `Library#writable_by?`.
    class MyHubTasksController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :require_active_member!
      rescue_from LibraryAccess::AccessDenied, with: :render_access_denied

      # GET /my/hub_tasks/todoset
      def show
        tasks = ProjectTasks.new(Current.user, library, q: params[:q])
        record_visit(tasks.todoset)
        render json: { project_todoset: tasks.as_json }
      end

      # GET /my/hub_tasks/academy_activities : the one list of each Academy activity
      # the person may open, as a card (`Academio::TaskCards`).
      def academy_activities
        render json: { date: Date.current.iso8601, academy_activities: ::Academio::TaskCards.new(Current.user, current_hub).as_json }
      end

      # PATCH /my/hub_tasks/todoset { shown_finished_lists } : le choix
      # d'affichage de la personne, comme l'onglet d'un projet.
      def update
        return render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused")) if impersonating?

        value = params[:shown_finished_lists]
        return render_error("invalid_value", :unprocessable_content, field: "listes_terminees_affichees") unless [ true, false, "true", "false", "1", "0" ].include?(value)

        todoset = library.ensure_todoset!(Current.user)
        shown = [ true, "true", "1" ].include?(value)
        Current.user.remember_view_preference!("todoset:#{todoset.id}:completed_lists", shown ? "1" : "0")
        render json: { project_todoset: { id: todoset.id, shown_finished_lists: shown } }
      end

      # GET /my/hub_tasks/todolists/:id
      def todolist
        page = ProjectTodolistPage.new(Current.user, library, params[:id])
        record_visit(page.list_recording)
        render json: { project_todolist: page.as_json }
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      # POST /my/hub_tasks/todolists { title, mini_project, objective,
      # responsible_id, ends_on, group_ids } : a list or a mini-project, born
      # with its access (a restricted one is never seen by others, even briefly).
      def create_todolist
        write_list(:created) { HubTodolist.create!(library, actor: Current.user, title: params[:title], attrs: list_attributes) }
      end

      # PATCH /my/hub_tasks/todolists/:id : the same keys but the title, each
      # only when present.
      def update_todolist
        write_list { hub_list.update!(list_attributes) }
      end

      # POST /my/hub_tasks/todolists/:id/files { signed_ids } (after POST /direct_uploads)
      def add_files
        write_list(:created) { hub_list.add_files!(params[:signed_ids]) }
      end

      # DELETE /my/hub_tasks/todolists/:id/files/:file_id
      def remove_file
        write_list { hub_list.remove_file!(params[:file_id]) }
      end

      # GET /my/hub_tasks/todos/:id
      def todo
        page = ProjectTodoPage.new(Current.user, library, current_hub, params[:id])
        record_visit(page.todo)
        render json: { project_todo: page.as_json }
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      # GET /my/hub_tasks/todos/:id/destinations : où ranger la tâche. Les
      # listes de la section d'abord, puis celles des projets où j'écris.
      def destinations
        page = ProjectTodoPage.new(Current.user, library, current_hub, params[:id])
        lists = TodoDestinations.new(Current.user, current_hub)
        render json: { destinations: { move: TodoDestinations.serialize(lists.lists(exclude: page.todo.parent_id)),
                                       copy: TodoDestinations.serialize(lists.lists) } }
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

      # A list of the section the person can open, whatever they want to do to it.
      def hub_list
        HubTodolist.new(ProjectTodolistPage.new(Current.user, library, params[:id]).list_recording, actor: Current.user)
      end

      def list_attributes
        params.permit(:mini_project, :objective, :responsible_id, :ends_on, group_ids: []).to_h
              .merge(params.key?(:group_ids) ? { "group_ids" => Array(params[:group_ids]) } : {})
      end

      def write_list(status = :ok)
        list = yield
        page = ProjectTodolistPage.new(Current.user, library, list.id)
        render json: { project_todolist: page.as_json }, status: status
      rescue ActiveRecord::RecordNotFound
        render_not_found
      rescue HubTodolist::Refused => e
        render_error(e.code, :unprocessable_content, field: e.field)
      rescue MessageAudience::UnknownGroup
        render_error("unknown_group", :unprocessable_content, field: "group_ids")
      rescue TodolistAudience::WouldLockYouOut
        render_error("would_lock_you_out", :unprocessable_content, field: "group_ids")
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "signed_ids")
      end

      def destination_param
        return nil if params[:destination_id].blank?

        Recording.where(bucket: library, recordable_type: Recording::TODO_CONTAINER_TYPES).active
                 .merge(Recording.openable_by(Current.user, current_hub)).find(params[:destination_id])
      end

      def require_active_member!
        return if LibraryAccess.active_member?(Current.user, current_hub)

        render_error("hub_tasks_forbidden", :forbidden)
      end

      def render_access_denied
        render_error("hub_tasks_forbidden", :forbidden)
      end

      # Comme l'onglet d'un projet : ouvrir compte comme une visite.
      def record_visit(recording)
        RecordingVisit.touch_visit(user: Current.user, recording: recording) if recording
      rescue StandardError
        nil
      end
    end
  end
end
