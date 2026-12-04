module Api
  module V1
    # v2: « Ce que X a fait récemment » (v1 `reports#person_activity`, ISC-39
    # art. 1161 #8), the activity of one member of the current hub (X-Hub-Id),
    # read with MY rights (`Event.visible_to`): a report is never a back door
    # into a project I cannot open. Same engine and shape as « Mon activité »
    # (`MonActivite`, `ActivityDays`, `EventCursor`), same `q` filter and cursor.
    # Someone outside the hub, or not human (v1 `hub_people`), answers 404.
    # `days` is the v1 period (7, 30 or 90 in the screen; 1..365, default 30).
    class PersonActivitiesController < BaseController
      include ActivityDays
      include EventCursor

      before_action -> { require_scope!(:projecto) }

      def show
        person = Current.hub.users.where(kind: "human").find(params[:id])
        q = params[:q].to_s.strip
        days = (params[:days].presence&.to_i || 30).clamp(1, 365)
        evenements = after_event_cursor(MonActivite.evenements(Current.user, Current.hub, q: q, actor: person, depuis: days.days.ago))
                       .limit(MonActivite::PAGE_LIMIT).to_a
        suite = next_event_cursor(evenements, MonActivite::PAGE_LIMIT)
        jetes = ActiviteDuProjet.jetes(evenements)
        montres = evenements.reject { |e| e.target_type == "Recording" && jetes.include?(e.target_id) }
        jours = build_days(montres, fold_creations: true)
        vue = MonActivite.new(jours: jours, suite: suite, continuation: continuation_of?(jours))
        render json: {
          person_activity: vue.as_json.merge(
            days: days,
            person: { id: person.id, name: person.full_name, display_name: person.display_name, me: person.id == Current.user.id }
          )
        }
      end
    end
  end
end
