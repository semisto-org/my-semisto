module Api
  module V1
    module Contenu
      # Les DOSSIERS de projets de l'accueil par jeton (`FoldersController`) :
      # lister, créer, renommer/recolorer/changer l'emoji, supprimer (les
      # projets sont déclassés, pas supprimés), réordonner la rangée (#824).
      # Tout est scopé à `current_hub.folders` : un id d'un autre hub est un 404
      # (ou ignoré dans un réordonnancement), jamais une fuite.
      class FoldersController < BaseController
        before_action :set_folder, only: %i[update destroy]

        # GET /folders
        def index
          render json: { folders: current_hub.folders.order(:position, :name).map { |f| folder_json(f) } }
        end

        # POST /folders — `name` (requis), `color`, `icon`.
        def create
          params.require(:name)
          folder = current_hub.folders.create!(folder_params)
          render json: { folder: folder_json(folder) }, status: :created
        end

        # PATCH /folders/{id}
        def update
          @folder.update!(folder_params)
          render json: { folder: folder_json(@folder) }
        end

        # DELETE /folders/{id} — `dependent: :nullify`.
        def destroy
          @folder.destroy!
          head :no_content
        end

        # PATCH /folders/reorder — `order: [{ id, position }]` ; un id étranger
        # au hub est ignoré par `Folder.reorder!`.
        def reorder
          Folder.reorder!(current_hub, order_entries)
          head :no_content
        end

        private

        def set_folder
          @folder = current_hub.folders.find(params[:id])
        end

        def folder_params
          params.permit(:name, :color, :icon).to_h.slice("name", "color", "icon")
        end

        def folder_json(folder)
          { id: folder.id, name: folder.name, color: folder.color, icon: folder.icon, position: folder.position }
        end
      end
    end
  end
end
