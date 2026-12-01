# ISC-33 governance — a project admin opts the project in/out of the cross-hub
# Nova network. Opting in exposes the project's data to Nova for OTHER hubs;
# opting out keeps it hub-local (preserving ISC-40 isolation).
class NovaSharingsController < ApplicationController
  before_action :require_hub
  before_action :require_admin
  before_action :set_project

  def create
    NovaSharingRule.find_or_create_by!(project: @project) { |r| r.shared_by = Current.user }
    redirect_to project_path(@project), notice: t("flash.nova_sharings.shared")
  end

  def destroy
    @project.nova_sharing_rule&.destroy
    redirect_to project_path(@project), notice: t("flash.nova_sharings.unshared")
  end

  private

  def set_project
    @project = current_hub.projects.find(params[:project_id])
  end
end
