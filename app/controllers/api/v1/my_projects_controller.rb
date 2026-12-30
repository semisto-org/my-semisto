module Api
  module V1
    # v2 : la liste des projets de la couche perso, tous hubs fusionnés
    # (`ProjetsPersonnels`). `vue` = « miens » (par défaut, ceux dont je suis
    # membre) ou « tous » (tout ce que je peux lire dans mes hubs).
    class MyProjectsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        render json: { my_projects: ProjetsPersonnels.new(Current.user, vue: params[:view].to_s).as_json }
      end

      # « Nouveau projet » (`projects#new` en v1) : types, outils du picker et
      # modèles du hub courant (`NouveauProjet`). La création passe ensuite par
      # `POST /projects` ou `POST /projects/from_template`, les portes de l'API.
      def new
        render json: { new_project: NouveauProjet.new(Current.user, Current.hub).as_json }
      end
    end
  end
end
