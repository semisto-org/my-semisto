module Network
  # ISC-621 (#778) — LES DÉPÔTS GITHUB GLOBAUX de Nova (`NovaSkillRepo` à
  # `hub_id` NULL).
  #
  # Le trou constaté : `HubSettings::NovaSkillReposController#create` fait
  # `current_hub.nova_skill_repos.create!` — il n'existait donc AUCUN chemin
  # pour créer une ligne globale, alors que l'écran de hub en affiche déjà la
  # section « 🌍 Globaux réseau ». Ce contrôleur est ce chemin.
  #
  # Il n'a pas d'`index` : ses lignes se lisent sur la page des savoirs
  # (`network/nova_skills#index`), qui est l'écran unique du sujet. La garde
  # superadmin vient d'`InterfaceController`, sur POST comme sur DELETE.
  class NovaSkillReposController < InterfaceController
    self.interface_key = "network"

    def create
      repo = NovaSkillRepo.new(repo_params)
      if repo.save
        redirect_to network_nova_skills_path, notice: t("flash.nova_skill_repos.added")
      else
        redirect_to network_nova_skills_path, alert: repo.errors.full_messages.to_sentence
      end
    end

    def destroy
      globaux.find(params[:id]).destroy!
      redirect_to network_nova_skills_path, notice: t("flash.nova_skill_repos.removed")
    end

    private

    # Comme pour les savoirs : la portée est forcée, jamais reçue. Un dépôt de
    # hub ne se retire pas d'ici (il n'est pas dans `globaux` → 404).
    def globaux = NovaSkillRepo.where(hub_id: nil)

    def repo_params
      params.require(:nova_skill_repo)
            .permit(:repo_url, :access_token)
            .merge(hub_id: nil, enabled: true)
    end
  end
end
