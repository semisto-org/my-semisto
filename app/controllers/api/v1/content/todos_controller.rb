module Api
  module V1
    module Content
      # Les TÂCHES par jeton, au geste près de l'écran (`TodosController`,
      # `SubtasksController`) : naître à sa place (pied, sous une tâche, en
      # tête, ou « libre » en tête d'outil), se corriger par clé présente, les
      # gestes groupés, le glisser (réordonner, imbriquer, désimbriquer), et les
      # sous-tâches d'une tâche ou d'une carte.
      #
      # Cocher/décocher existe déjà (`PATCH /recordings/{id}` avec `completed`),
      # comme assigner (`PATCH /recordings/{id}/assignees`) ; ils restent là.
      class TodosController < BaseController
        TODO_FIELDS = %i[title due_on notes recurrence recurrence_until assignee_ids
                         completion_watcher_ids subtask_titles subtask_assignee_ids subtask_due_ons].freeze

        # 422 not_project_members : un assigné qui ne voit pas le projet, refusé
        # avant toute écriture (même code que PATCH /recordings/{id}/assignees).
        rescue_from TodoComposer::NotProjectMembers do |e|
          render_error("not_project_members", :unprocessable_content, user_ids: e.user_ids)
        end

        # POST /todolists/{id}/todos — le conteneur est une liste OU un groupe
        # (#649). `apres` (id d'une tâche) insère dessous ; `en_tete` en tête.
        def create
          list = recording_of!(Recording::TODO_CONTAINER_TYPES, params[:todolist_id])
          compose_in(list)
        end

        # POST /todosets/{id}/todos — ISC-598 : la tâche LIBRE, sans liste
        # choisie ; son conteneur est la todolist système du todoset.
        def create_loose
          list = recording_of!("Todoset", params[:todoset_id]).loose_todolist!(creator: Current.user)
          compose_in(list)
        end

        # PATCH /todos/{id} — l'édition de la page tâche, par clé présente :
        # titre, échéance, plage, notes, assignés, guetteurs, sous-tâches à
        # ajouter (`subtask_titles`…) ou à corriger (`subtasks: { "<id>" =>
        # { title, completed, trash } }`), règle de récurrence, `completed`.
        def update
          recording = recording_of!("Todo", params[:id])
          attrs = present_keys(*TODO_FIELDS, :subtasks, :completed)
          require_readable_body!("notes_not_editable", "notes", attrs.key?(:notes), recording.recordable.notes)
          # Les notes gardent leurs fichiers joints : gardés, neufs (envoi direct) ou retirés,
          # comme la description d'une liste.
          if attrs[:notes].present?
            attrs[:notes] = RichBodyWithAttachments.resolve(attrs[:notes].to_s, user: Current.user, hub: Current.hub,
                                                          existants: RichBodyWithAttachments.sgids_of(recording.recordable.notes))
          end
          todo = TodoComposer.revised!(recording, attrs, actor: Current.user)
          render_with_warning(recording.reload, attrs.key?(:assignee_ids) ? TodoComposer.absent_assignees(todo) : [])
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "notes")
        end

        # POST /todosets/{id}/todos/bulk — #791 : assign | due | shift | move |
        # archive | trash. La corbeille en masse exige `confirmed: true`, comme
        # l'écran (règle Michael du 2026-08-05).
        def bulk
          todoset = recording_of!("Todoset", params[:todoset_id])
          op = params.require(:bulk_action)
          return render_error("unknown_bulk_action", :unprocessable_content, allowed: TodoBulk::ACTIONS) unless TodoBulk::ACTIONS.include?(op)

          selection = TodoBulk.selection(scope: visible_recordings, todoset: todoset, ids: params[:ids])
          return render_error("empty_selection", :unprocessable_content) if selection.empty?
          return render_error("confirmation_required", :unprocessable_content) if op == "trash" && !bool(params[:confirmed])

          target = recording_of!(Recording::TODO_CONTAINER_TYPES, params.require(:target_id)) if op == "move"
          batch = TodoBulk.new(selection: selection, actor: Current.user)
          count = batch.call(op, assignee_ids: params[:assignee_ids], due_on: params[:due_on],
                               days: params[:days], target: target)
          render json: { bulk_action: op, count: count, absent_assignees: absent_json(batch.absent) }
        end

        # PATCH /todolists/{id}/todos/reorder — ISC-613 : l'ordre COMPLET du
        # conteneur ; un id d'un autre conteneur y est d'abord déménagé.
        def reorder
          container = recording_of!(Recording::TODO_CONTAINER_TYPES, params[:todolist_id])
          TodoComposer.reorder!(container, order_entries, scope: visible_recordings, actor: Current.user)
          head :no_content
        end

        # POST /todos/{id}/nest — la tâche devient une sous-tâche de `host_id`.
        # Les cinq refus vivent au modèle (`nest_under_todo!`) : 422 nommé.
        def nest
          todo = recording_of!("Todo", params[:id])
          host = recording_of!("Todo", params.require(:host_id))
          todo.nest_under_todo!(host, actor: Current.user)
          render_recording(todo.reload)
        rescue ArgumentError => e
          render_error("nest_refused", :unprocessable_content, reason: e.message)
        end

        # POST /todos/{id}/unnest — la sous-tâche ressort au rang de tâche, dans
        # `list_id` ou, par défaut, la liste de son porteur.
        def unnest
          todo = recording_of!("Todo", params[:id])
          list = params[:list_id].present? ? recording_of!(Recording::TODO_CONTAINER_TYPES, params[:list_id]) : todo.parent&.parent
          return render_error("nest_refused", :unprocessable_content, reason: "no_list") unless list

          todo.unnest_to_list!(list, actor: Current.user)
          render_recording(todo.reload)
        rescue ArgumentError => e
          render_error("nest_refused", :unprocessable_content, reason: e.message)
        end

        # ── Sous-tâches d'une tâche OU d'une carte (ISC-126/133) ──────────────

        # POST /recordings/{id}/subtasks
        def create_subtask
          parent = recording_of!(SubtaskComposer::PARENT_TYPES, params[:id])
          subtask = SubtaskComposer.add!(parent, creator: Current.user, title: params.require(:title),
                                                 due_on: params[:due_on], assignee_ids: params[:assignee_ids])
          render_recording(subtask, status: :created)
        end

        # DELETE /recordings/{id}/subtasks/{subtask_id} — la corbeille de la
        # spine (récupérable), bornée aux enfants du parent visé.
        def destroy_subtask
          parent = recording_of!(SubtaskComposer::PARENT_TYPES, params[:id])
          parent.children.where(recordable_type: "Todo").find(params[:subtask_id]).trash!
          head :no_content
        end

        # PATCH /recordings/{id}/subtasks/reorder — un id étranger est ignoré.
        def reorder_subtasks
          parent = recording_of!(SubtaskComposer::PARENT_TYPES, params[:id])
          SubtaskComposer.reorder!(parent, order_entries)
          head :no_content
        end

        private

        def compose_in(list)
          attrs = present_keys(*TODO_FIELDS)
          return render_error("title_required", :unprocessable_content) if attrs[:title].to_s.squish.blank?

          recording = TodoComposer.add!(list, creator: Current.user, attrs: attrs,
                                              apres: params[:apres], en_tete: bool(params[:en_tete]) || nil)
          render_with_warning(recording, TodoComposer.absent_assignees(recording.recordable), status: :created)
        end

        # #823 — l'absence INFORME, elle n'interdit pas : la tâche est assignée,
        # et la réponse dit qui est absent (l'écran le dit en flash).
        def render_with_warning(recording, absent, status: :ok)
          payload = JSON.parse(RecordingResource.new(recording).serialize)
          payload["absent_assignees"] = absent_json(absent) if absent.any?
          render json: payload, status: status
        end

        def absent_json(absent)
          absent.map { |u| { id: u.id, name: u.display_name, back_on: u.away_return_on } }
        end
      end
    end
  end
end
