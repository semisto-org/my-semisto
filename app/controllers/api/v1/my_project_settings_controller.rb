module Api
  module V1
    # v2 : « Réglages du projet » (`ReglagesDuProjet`). Le projet se résout
    # comme son accueil (`AccueilDuProjet.trouver`) ; 404 sinon. L'écran est un
    # réglage : `Project#manageable_by?` (admin du hub ou « Admin du projet »),
    # 403 `project_admins_only` pour tout autre, comme `projects#edit` en v1.
    # Les gestes passent par les portes existantes, avec le hub du projet en
    # X-Hub-Id : PATCH /projects/{id}, PATCH /projects/{id}/tools/{tool_id},
    # POST /projects/{id}/trash.
    class MyProjectSettingsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        project = AccueilDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = project.hub
        require_scope!(:projecto)
        return if performed?
        return render_error("project_admins_only", :forbidden) unless project.manageable_by?(Current.user)

        render json: { project_settings: ReglagesDuProjet.new(Current.user, project).as_json }
      end
    end
  end
end
