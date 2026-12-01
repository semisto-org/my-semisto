class NeedleUpdatesController < ApplicationController
  before_action :require_hub

  # Create a NeedleUpdate (project health) from the dropdown in the project header.
  # Hub isolation: the project is scoped through `current_hub`, so a project in
  # another hub is simply not found. Project access: only a member of the project
  # may change its health (ISC-39 / ISC-46).
  def create
    @project = current_hub.projects.find(params[:project_id])
    head :forbidden and return unless @project.member_ids.include?(Current.user.id)

    p = params.require(:needle_update).permit(:status, :note)
    @needle = @project.needle_updates.create!(person: Current.user, status: p[:status], note: p[:note])

    respond_to do |format|
      format.turbo_stream # replaces the #project_needle frame with the fresh pill
      format.html { redirect_to @project, notice: t("flash.needle_updates.updated") }
    end
  end
end
