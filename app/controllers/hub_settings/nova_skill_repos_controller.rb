module HubSettings
  # ISC-34 — configure where Nova loads her skills (GitHub repos) for this hub.
  class NovaSkillReposController < BaseController
    def index
      @repos = NovaSkillRepo.where(hub: current_hub).order(:created_at)
      @global = NovaSkillRepo.where(hub: nil).order(:created_at)
    end

    def create
      current_hub.nova_skill_repos.create!(
        repo_url: params.require(:nova_skill_repo).permit(:repo_url)[:repo_url],
        access_token: params.require(:nova_skill_repo).permit(:access_token)[:access_token],
        enabled: true
      )
      redirect_to hub_settings_nova_skill_repos_path, notice: t("flash.nova_skill_repos.added")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to hub_settings_nova_skill_repos_path, alert: e.record.errors.full_messages.to_sentence
    end

    def destroy
      NovaSkillRepo.where(hub: current_hub).find(params[:id]).destroy
      redirect_to hub_settings_nova_skill_repos_path, notice: t("flash.nova_skill_repos.removed")
    end
  end
end
