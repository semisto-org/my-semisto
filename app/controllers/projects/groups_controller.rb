module Projects
  # #52 — création d'un groupe (ISC-46) depuis l'écran « Personnes » du projet.
  # Les groupes restent hub-level ; on revient sur l'écran projet après création.
  # La gestion fine (membres, suppression) vit dans HubSettings::GroupsController.
  class GroupsController < ApplicationController
    before_action :require_hub
    before_action :set_project
    before_action :require_manage!

    def create
      name = params.require(:group).permit(:name)[:name]
      current_hub.groups.create!(name: name)
      redirect_to project_people_path(@project), notice: t("flash.groups.created")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to project_people_path(@project), alert: e.record.errors.full_messages.to_sentence
    end

    private

    def set_project
      @project = current_hub.projects.find(params[:project_id])
      head :not_found unless visible?(@project)
    end

    def visible?(project)
      project.access == "all_access" || project.members.include?(Current.user) || current_membership&.admin?
    end

    def require_manage!
      redirect_to project_people_path(@project), alert: t("flash.project_people.not_allowed") unless current_membership&.admin?
    end
  end
end
