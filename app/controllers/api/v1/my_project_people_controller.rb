module Api
  module V1
    # v2 : « Les personnes du projet » (`PersonnesDuProjet`). Le projet se
    # résout comme son accueil (`AccueilDuProjet.trouver`) : l'un de mes hubs,
    # ouvrable par moi, ni gabarit ni Builder ; 404 sinon. Les gestes passent
    # par les portes existantes, avec le hub du projet en X-Hub-Id :
    # POST /projects/{id}/people, POST /projects/{id}/invitations,
    # DELETE /projects/{id}/people/{user_id} et
    # PATCH /my/hub/settings/projects/{id}/members/{user_id}/role.
    class MyProjectPeopleController < BaseController
      before_action -> { require_scope!(:projecto) }
      # Qui peut lire un projet n'en change pas les droits d'accès par un jeton :
      # la bascule est un geste de l'écran (403 `screen_only` sinon).
      before_action :require_screen!, only: :access

      def show
        project = AccueilDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = project.hub
        require_scope!(:projecto)
        return if performed?

        render json: { project_people: PersonnesDuProjet.new(Current.user, project).as_json }
      end

      # PATCH /my/projects/{project_id}/people/access : la bascule `invite_only` /
      # `all_access` de la phrase d'accès de `projects/people#show`. Mêmes droits
      # que la v1 : admin du hub (c'est lui qui voit le lien), jamais le QG, qui
      # reste ouvert à tout le hub.
      def access
        project = AccueilDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = project.hub
        require_scope!(:projecto)
        return if performed?
        require_api_admin!
        return if performed?

        access = params[:access].to_s
        return render_error("invalid_access", :unprocessable_content, field: "access") unless Project::ACCESSES.include?(access)
        if access != "all_access" && project.hq?
          return render_error("hq_access_fixed", :unprocessable_content, field: "access")
        end

        project.update!(access: access)
        render json: { project_people: PersonnesDuProjet.new(Current.user, project.reload).as_json }
      end
    end
  end
end
