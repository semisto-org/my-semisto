module Api
  module V1
    module Network
      # ISC-621 (#778) : les dépôts GitHub GLOBAUX de Nova (`hub_id` NULL), qui
      # apparaissent dans la section « Globaux réseau » de chaque hub. Gestes
      # d'écran seulement (`require_screen!`). Le jeton d'accès s'écrit et ne se
      # relit jamais (`has_token`). Un dépôt de hub n'est pas dans `globaux` :
      # 404 ici, il se retire depuis les Réglages de son hub.
      class NovaSkillReposController < BaseController
        before_action :require_screen!

        def self.repo_json(repo)
          { id: repo.id, url: repo.repo_url, enabled: repo.enabled, has_token: repo.access_token.present? }
        end

        def create
          champs = params.permit(:repo_url, :access_token)
          champs = champs.merge(params[:nova_skill_repo].permit(:repo_url, :access_token)) if params[:nova_skill_repo].respond_to?(:permit)
          repo = NovaSkillRepo.create!(repo_url: champs[:repo_url], access_token: champs[:access_token].presence,
                                       hub_id: nil, enabled: true)
          render json: { nova_skill_repo: self.class.repo_json(repo) }, status: :created
        end

        def destroy
          NovaSkillRepo.where(hub_id: nil).find(params[:id]).destroy!
          head :no_content
        end
      end
    end
  end
end
