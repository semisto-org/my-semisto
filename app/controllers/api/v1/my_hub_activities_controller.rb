module Api
  module V1
    # v2 : le fil d'activité du hub (`HubActivity`). Le fil est celui de la v1
    # (`ActivityController#feed` et `#page`), tranche par tranche, calculé par le
    # MÊME moteur (`ActivityDays#activity_feed_scope`, `activity_slice`,
    # `build_days` avec `fold_ancestors` et le pointage de la tranche,
    # `EventCursor`) : `Event.visible_to` borne au hub courant ET à l'accès projet
    # (un projet sur invitation dont je ne suis pas n'y passe jamais).
    #
    # Filtres : project_id, person_id (validé contre les membres du hub, comme en
    # v1), q (titre de l'élément, nom du projet, nom de l'acteur). La tranche
    # suivante se demande avec le curseur rendu dans `more_available`, les mêmes filtres.
    class MyHubActivitiesController < BaseController
      include ActivityDays
      include EventCursor

      PAGE_LIMIT = ::ActivityController::PAGE_LIMIT

      before_action -> { require_scope!(:projecto) }

      def show
        hub = Current.hub
        projects = HubActivity.filterable_projects(Current.user, hub)
        people = hub.users.by_name.to_a
        # Un filtre n'est pris que s'il est scalaire : `project_id[]=1` serait un tableau.
        project_id = scalaire(:project_id)
        person_id = scalaire(:person_id)
        person_id = nil unless person_id && people.any? { |u| u.id.to_s == person_id.to_s }
        q = params[:q].to_s.strip

        scope = after_event_cursor(activity_feed_scope(hub: hub, project_id: project_id, person_id: person_id, q: q))
        events = activity_slice(scope, limit: PAGE_LIMIT)
        rest = next_event_cursor(events, PAGE_LIMIT)
        days = build_days(events, fold_ancestors: true,
                           clockings: activity_clockings(events, rest, hub: hub, person: person_id, project: project_id, q: q))
        view = HubActivity.new(hub, days: days, more_available: rest, continuation: continuation_of?(days),
                                projects: projects, people: people,
                                filters: { project_id: project_id&.to_i, person_id: person_id&.to_i, q: q })
        render json: { hub_activity: view.as_json }
      end

      private

      def scalaire(key)
        value = params[key]
        value.is_a?(String) || value.is_a?(Integer) ? value.to_s.presence : nil
      end
    end
  end
end
