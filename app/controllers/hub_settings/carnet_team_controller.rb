module HubSettings
  # 2026-10-23 — L'ÉQUIPE ÉDITORIALE des carnets : les admins désignent les
  # relecteurs (un binôme) et le graphiste, parmi les membres du hub. Ils
  # reçoivent les emails du circuit et travaillent dans l'atelier de My Semisto.
  class CarnetTeamController < BaseController
    def show
      return redirige_vers_react
      @candidates = Carnet.author_candidates(current_hub)
      @reviewers = CarnetTeamMember.members_for(current_hub, "reviewer").to_a
      @designers = CarnetTeamMember.members_for(current_hub, "designer").to_a
    end

    def update
      CarnetTeamMember.assign!(current_hub, "reviewer", params[:reviewer_ids]) if params.key?(:reviewer_ids)
      CarnetTeamMember.assign!(current_hub, "designer", params[:designer_ids]) if params.key?(:designer_ids)
      redirect_to hub_settings_carnet_team_path, notice: t("carnets.admin.team.flash.saved")
    end
  end
end
