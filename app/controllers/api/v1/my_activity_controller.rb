module Api
  module V1
    # v2 : « Mon activité » (`MonActivite`). Le fil est celui de la v1
    # (`MyActivityController`, #742), tranche par tranche, calculé par le MÊME
    # moteur (`ActivityDays#build_days` avec `fold_creations`, `EventCursor`) et
    # sur le MÊME périmètre (`MonActivite.evenements` : mes événements du hub
    # courant, l'accès projet honoré). `q` filtre comme le champ de la v1.
    #
    # La tranche suivante se demande avec le curseur rendu dans `suite`
    # (`cursor_at`, `cursor_id`, `after_day`), plus le même `q`.
    class MyActivityController < BaseController
      include ActivityDays
      include EventCursor

      before_action -> { require_scope!(:projecto) }

      def show
        q = params[:q].to_s.strip
        events = after_event_cursor(MonActivite.evenements(Current.user, Current.hub, q: q)).limit(MonActivite::PAGE_LIMIT).to_a
        # Le curseur se prend sur la tranche ENTIÈRE ; la corbeille ne se retire qu'ensuite.
        rest = next_event_cursor(events, MonActivite::PAGE_LIMIT)
        discarded = ActiviteDuProjet.jetes(events)
        shown = events.reject { |e| e.target_type == "Recording" && discarded.include?(e.target_id) }
        days = build_days(shown, fold_creations: true)
        view = MonActivite.new(jours: days, suite: rest, continuation: continuation_of?(days))
        render json: { my_activity: view.as_json }
      end
    end
  end
end
