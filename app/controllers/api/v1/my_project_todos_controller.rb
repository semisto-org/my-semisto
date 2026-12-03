module Api
  module V1
    # v2: the page of one to-do (`ProjectTodoPage`), by the same door as the
    # project's Tasks tab. The React app only knows the project id: it resolves
    # in ITS hub, which must be one of mine, then in `Project.openable_by` of
    # that hub (the v1 screen's door). A to-do outside the project's visible
    # To-dos tool, in the trash, or a project I cannot open answer 404.
    class MyProjectTodosController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        in_project_hub do |project, hub|
          page = ProjectTodoPage.new(Current.user, project, hub, params[:id])
          note_visit(page.todo)
          render json: { project_todo: page.as_json }
        end
      end

      # Where the to-do can be moved or copied, read only when the person opens
      # the gesture (v1 computes it the same way, on opening). Move leaves the
      # current container out; copy offers it. Writable projects of the to-do's
      # hub only (`TodoDestinations`, the v1 line menu's list).
      def destinations
        in_project_hub do |project, hub|
          page = ProjectTodoPage.new(Current.user, project, hub, params[:id])
          lists = TodoDestinations.new(Current.user, hub)
          render json: { destinations: { move: serialize(lists.lists(exclude: page.todo.parent_id)), copy: serialize(lists.lists) } }
        end
      end

      private

      def serialize(groups)
        groups.map do |g|
          { project: { id: g[:project].id, name: g[:project].name }, entries: g[:entries].map { |(label, id)| { id: id, label: label } } }
        end
      end

      # Like `todos#show` in v1: opening the to-do counts as a visit. A comfort
      # trace never fails the read.
      def note_visit(todo)
        RecordingVisit.touch_visit(user: Current.user, recording: todo)
      rescue StandardError
        nil
      end

      def in_project_hub
        project = Project.find(params[:project_id])
        hub = Current.user.memberships.find_by(hub_id: project.hub_id)&.hub
        raise ActiveRecord::RecordNotFound unless hub

        Current.set(hub: hub) do
          # The scope is judged in the PROJECT's hub, not only the token's.
          next render_error("insufficient_scope", :forbidden, required: "projecto") unless @current_api_token.scope?(:projecto, hub)

          yield Project.openable_by(Current.user, hub).where(is_template: false).find(project.id), hub
        end
      end
    end
  end
end
