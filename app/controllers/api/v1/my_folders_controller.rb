module Api
  module V1
    # v2 : les dossiers de projets pour l'app React (`ProjectFolders`).
    #
    #   GET /my/folders      la rangée « Dossiers » de chacun de mes hubs
    #   GET /my/folders/:id  la page d'un dossier du hub choisi (`X-Hub-Id`) :
    #                        projets, activité, porte des archivés
    #
    # Le dossier se cherche DANS `Current.hub` : l'id d'un autre hub est un 404,
    # jamais une lecture. Créer, renommer et supprimer un dossier passent par
    # `POST|PATCH|DELETE /folders` (`Content::FoldersController`), ranger un
    # projet par `PATCH /projects/:id` (`folder_id`).
    class MyFoldersController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        folders = Current.user.memberships.includes(:hub).order(:created_at, :id).map(&:hub).flat_map do |hub|
          next [] unless @current_api_token.scope?(:projecto, hub)

          ProjectFolders.new(Current.user, hub).row_for
        end
        render json: { my_folders: { folders: folders } }
      end

      def show
        folder = Current.hub.folders.find(params[:id])
        render json: { my_folder: ProjectFolders.new(Current.user, Current.hub).page(folder) }
      end
    end
  end
end
