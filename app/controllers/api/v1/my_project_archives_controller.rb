module Api
  module V1
    # v2 : « Projets archivés » du hub courant (`ArchivesDesProjets`), avec les
    # projets à la corbeille pour les admins du hub. `folder_id` filtre sur un
    # dossier du hub (404 hors hub). Désarchiver : PATCH /projects/{id}.
    class MyProjectArchivesController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        render json: { project_archives: ArchivesDesProjets.new(Current.user, Current.hub, dossier_id: params[:folder_id]).as_json }
      end
    end
  end
end
