# v2: the React app only knows a project's id. The project resolves in ITS hub,
# which must be one of mine, then in `Project.openable_by` of that hub (the v1
# screen's door); the projecto scope is judged in that hub too. Anything else
# answers 404, like a missing project. Shared by the « Docs & fichiers » pages.
module ProjectHubResolution
  extend ActiveSupport::Concern

  private

  def in_project_hub
    project = Project.find(params[:project_id])
    hub = Current.user.memberships.find_by(hub_id: project.hub_id)&.hub
    raise ActiveRecord::RecordNotFound unless hub

    Current.set(hub: hub) do
      next render_error("insufficient_scope", :forbidden, required: "projecto") unless @current_api_token.scope?(:projecto, hub)

      yield Project.openable_by(Current.user, hub).where(is_template: false).find(project.id), hub
    end
  end
end
