module Api
  module V1
    # v2 : l'onglet « Activité » d'un projet (`ActiviteDuProjet`). Le fil est
    # celui de la v1, tranche par tranche, calculé par le MÊME moteur
    # (`ActivityDays`, `EventCursor`) avec les MÊMES réglages que
    # `Projects::ActivityController` : `activity_feed_scope` borné au projet,
    # `activity_slice` (plafond de l'écran du hub), `build_days` avec
    # `fold_ancestors` et le pointage de la tranche.
    #
    # Le scope se juge d'abord, avant toute recherche (un jeton sans `projecto`
    # ne sonde rien), puis à nouveau dans le hub du PROJET. Un projet hors de
    # mes hubs, fermé pour moi (sur invitation sans en être membre), à la
    # corbeille, un gabarit ou le projet du Builder : 404.
    #
    # La tranche suivante se demande avec le curseur rendu dans `suite`
    # (`cursor_at`, `cursor_id`, `after_day`), comme l'URL du cadre v1.
    class MyProjectActivitiesController < BaseController
      include ActivityDays
      include EventCursor

      PAGE_LIMIT = ::ActivityController::PAGE_LIMIT

      before_action -> { require_scope!(:projecto) }

      def show
        projet = ActiviteDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = projet.hub
        require_scope!(:projecto)
        return if performed?

        evenements = activity_slice(after_event_cursor(activity_feed_scope(hub: projet.hub, project_id: projet.id)),
                                    limit: PAGE_LIMIT)
        suite = next_event_cursor(evenements, PAGE_LIMIT)
        jours = build_days(evenements, fold_ancestors: true,
                           pointages: activity_pointages(evenements, suite, hub: projet.hub, project: projet.id))
        vue = ActiviteDuProjet.new(Current.user, projet, jours: jours, suite: suite, continuation: continuation_of?(jours))
        render json: { project_activity: vue.as_json }
      end
    end
  end
end
