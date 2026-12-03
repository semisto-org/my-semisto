module Api
  module V1
    # v2: the « Rétrospective » tool of a project (`ProjectRetrospectivesPage`).
    # The React app only knows the project id: it resolves in ITS hub, which
    # must be one of mine, then in `Project.openable_by` of that hub (the v1
    # screen's door). `board_id` (optional) picks one of the project's visible
    # retrospective boards; another id, a project without the tool, a retro
    # outside the board or in the trash answer 404. Read only: the gestures go
    # through `POST /recordings` and `PATCH /recordings/{id}`.
    class MyProjectRetrospectivesController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        in_project_hub do |page|
          render json: { project_retrospectives: page.as_json }
        end
      end

      def show
        in_project_hub do |page|
          render json: { project_retrospective: page.retrospective(params[:id]) }
        end
      end

      private

      def in_project_hub
        project = Project.find(params[:project_id])
        hub = Current.user.memberships.find_by(hub_id: project.hub_id)&.hub
        raise ActiveRecord::RecordNotFound unless hub

        Current.set(hub: hub) do
          # The scope is judged in the PROJECT's hub, not only the token's.
          next render_error("insufficient_scope", :forbidden, required: "projecto") unless @current_api_token.scope?(:projecto, hub)

          project = Project.openable_by(Current.user, hub).where(is_template: false).find(project.id)
          yield ProjectRetrospectivesPage.new(Current.user, project, hub, board_id: params[:board_id])
        rescue ProjectRetrospectivesPage::UnknownBoard
          raise ActiveRecord::RecordNotFound
        end
      end
    end
  end
end
