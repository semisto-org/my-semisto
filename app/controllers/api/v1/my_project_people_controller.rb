module Api
  module V1
    # v2 : « Les personnes du projet » (`PersonnesDuProjet`). Le projet se
    # résout comme son accueil (`AccueilDuProjet.trouver`) : l'un de mes hubs,
    # ouvrable par moi, ni gabarit ni Builder ; 404 sinon. Les gestes passent
    # par les portes existantes, avec le hub du projet en X-Hub-Id :
    # POST /projects/{id}/people, POST /projects/{id}/invitations,
    # DELETE /projects/{id}/people/{user_id} et
    # PATCH /my/hub/reglages/projets/{id}/members/{user_id}/role.
    class MyProjectPeopleController < BaseController
      before_action -> { require_scope!(:projecto) }
      # Qui peut lire un projet n'en change pas les droits d'accès par un jeton :
      # la bascule est un geste de l'écran (403 `screen_only` sinon).
      before_action :require_screen!, only: :access

      def show
        projet = AccueilDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = projet.hub
        require_scope!(:projecto)
        return if performed?

        render json: { project_people: PersonnesDuProjet.new(Current.user, projet).as_json }
      end

      # PATCH /my/projects/{project_id}/people/access : la bascule `invite_only` /
      # `all_access` de la phrase d'accès de `projects/people#show`. Mêmes droits
      # que la v1 : admin du hub (c'est lui qui voit le lien), jamais le QG ni le
      # Builder, qui restent ouverts à tout le hub.
      def access
        projet = AccueilDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = projet.hub
        require_scope!(:projecto)
        return if performed?
        require_api_admin!
        return if performed?

        acces = params[:access].to_s
        return render_error("invalid_access", :unprocessable_content, field: "access") unless Project::ACCESSES.include?(acces)
        if acces != "all_access" && (projet.hq? || projet.builder?)
          return render_error(projet.hq? ? "hq_access_fixed" : "builder_access_fixed", :unprocessable_content, field: "access")
        end

        projet.update!(access: acces)
        render json: { project_people: PersonnesDuProjet.new(Current.user, projet.reload).as_json }
      end
    end
  end
end
