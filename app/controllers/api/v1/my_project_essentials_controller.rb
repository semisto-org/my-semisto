module Api
  module V1
    # v2 : « L'essentiel » d'un projet (`Projects::ActivityController#show` en v1),
    # contenu par défaut de l'onglet « Activité ». Le projet se résout comme le fil
    # (`ProjectActivity.trouver`) : hors de mes hubs, fermé pour moi, à la
    # corbeille, gabarit ou Builder, 404. Le scope se juge avant toute recherche.
    class MyProjectEssentialsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        project = ProjectActivity.find(Current.user, params[:project_id]) or return render_not_found
        Current.hub = project.hub
        require_scope!(:projecto)
        return if performed?

        period = params[:period]
        digest = Reports::ActivityDigest.new(user: Current.user, hub: project.hub, period: (period.to_s if period.is_a?(String)), project: project.id)
        view = ProjectActivity.new(Current.user, project, days: [], more_available: nil, continuation: false).as_json
        render json: { project_essentials: PeriodEssentials.new(digest).as_json.merge(view.slice(:project, :tabs)) }
      end
    end
  end
end
