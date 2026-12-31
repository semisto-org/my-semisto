module Api
  module V1
    # v2 : l'onglet « Activité » d'un projet (`ProjectActivity`). Le fil est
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
    # La tranche suivante se demande avec le curseur rendu dans `more_available`
    # (`cursor_at`, `cursor_id`, `after_day`), comme l'URL du cadre v1.
    class MyProjectActivitiesController < BaseController
      include ActivityDays
      include EventCursor

      PAGE_LIMIT = ::ActivityController::PAGE_LIMIT

      before_action -> { require_scope!(:projecto) }

      def show
        project = ProjectActivity.find(Current.user, params[:project_id]) or return render_not_found
        Current.hub = project.hub
        require_scope!(:projecto)
        return if performed?

        events = activity_slice(after_event_cursor(activity_feed_scope(hub: project.hub, project_id: project.id)),
                                    limit: PAGE_LIMIT)
        rest = next_event_cursor(events, PAGE_LIMIT)
        days = build_days(events, fold_ancestors: true,
                           clockings: activity_clockings(events, rest, hub: project.hub, project: project.id))
        view = ProjectActivity.new(Current.user, project, days: days, more_available: rest, continuation: continuation_of?(days))
        render json: { project_activity: view.as_json }
      end
    end
  end
end
