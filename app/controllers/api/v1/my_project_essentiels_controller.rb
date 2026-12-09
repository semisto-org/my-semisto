module Api
  module V1
    # v2 : « L'essentiel » d'un projet (`Projects::ActivityController#show` en v1),
    # contenu par défaut de l'onglet « Activité ». Le projet se résout comme le fil
    # (`ActiviteDuProjet.trouver`) : hors de mes hubs, fermé pour moi, à la
    # corbeille, gabarit ou Builder, 404. Le scope se juge avant toute recherche.
    class MyProjectEssentielsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        projet = ActiviteDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = projet.hub
        require_scope!(:projecto)
        return if performed?

        periode = params[:period]
        digest = Reports::ActivityDigest.new(user: Current.user, hub: projet.hub, period: (periode.to_s if periode.is_a?(String)), project: projet.id)
        vue = ActiviteDuProjet.new(Current.user, projet, jours: [], suite: nil, continuation: false).as_json
        render json: { project_essentiel: EssentielDeLaPeriode.new(digest).as_json.merge(vue.slice(:projet, :onglets)) }
      end
    end
  end
end
