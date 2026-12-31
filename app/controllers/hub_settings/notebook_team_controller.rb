module HubSettings
  # 2026-10-23 — L'ÉQUIPE ÉDITORIALE des carnets : les admins désignent les
  # relecteurs (un binôme) et le graphiste, parmi les membres du hub. Ils
  # reçoivent les emails du circuit et travaillent dans l'atelier de My Semisto.
  class NotebookTeamController < BaseController
    def show
      redirects_to_react
    end

    def update
      NotebookTeamMember.assign!(current_hub, "reviewer", params[:reviewer_ids]) if params.key?(:reviewer_ids)
      NotebookTeamMember.assign!(current_hub, "designer", params[:designer_ids]) if params.key?(:designer_ids)
      redirect_to hub_settings_notebook_team_path, notice: t("carnets.admin.team.flash.saved")
    end
  end
end
