module Api
  module V1
    module HubSettings
      # ISC-34 — les dépôts GitHub d'où Nova charge ses skills, pour CE hub. Les
      # dépôts globaux (hub nul) se lisent (`global: true`) mais ne se retirent
      # pas d'ici : `find` est borné au hub.
      #
      # Le jeton d'accès GitHub s'ÉCRIT mais ne se RELIT jamais : la réponse dit
      # seulement s'il y en a un (`has_access_token`). Un secret qu'une API rend
      # est un secret qui finit dans un journal.
      class NovaSkillReposController < BaseController
        def index
          repos = NovaSkillRepo.where(hub_id: [ current_hub.id, nil ]).order(Arel.sql("hub_id NULLS FIRST"), :created_at)
          render json: { nova_skill_repos: repos.map { |r| repo_json(r) } }
        end

        def create
          champs = attrs(:nova_skill_repo, :repo_url, :access_token)
          repo = current_hub.nova_skill_repos.create!(repo_url: champs[:repo_url], access_token: champs[:access_token],
                                                      enabled: true)
          render json: { nova_skill_repo: repo_json(repo) }, status: :created
        end

        def destroy
          NovaSkillRepo.where(hub: current_hub).find(params[:id]).destroy
          head :no_content
        end

        private

        def repo_json(repo)
          { id: repo.id, repo_url: repo.repo_url, enabled: repo.enabled,
            global: repo.hub_id.nil?, has_access_token: repo.access_token.present? }
        end
      end
    end
  end
end
