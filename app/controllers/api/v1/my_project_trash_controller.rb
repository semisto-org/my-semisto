module Api
  module V1
    # v2 : la corbeille et les éléments archivés d'un projet (`CorbeilleDuProjet`),
    # en lecture. Le projet se résout dans l'un de mes hubs, avec la porte de
    # l'appartenance de la v1 ; 404 sinon. Restaurer passe par
    # POST /recordings/{id}/restore, avec le hub du projet en X-Hub-Id.
    class MyProjectTrashController < BaseController
      before_action -> { require_scope!(:projecto) }

      def trash
        screen = ecran_du_projet
        render json: { project_trash: screen.corbeille } if screen
      end

      def archived
        screen = ecran_du_projet
        render json: { project_archived: screen.archives } if screen
      end

      private

      def ecran_du_projet
        screen = CorbeilleDuProjet.trouver(Current.user, params[:project_id])
        unless screen
          render_not_found
          return nil
        end

        Current.hub = screen.projet.hub
        require_scope!(:projecto)
        performed? ? nil : screen
      end
    end
  end
end
