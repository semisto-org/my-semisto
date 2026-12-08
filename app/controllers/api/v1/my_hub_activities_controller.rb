module Api
  module V1
    # v2 : le fil d'activité du hub (`ActiviteDuHub`). Le fil est celui de la v1
    # (`ActivityController#feed` et `#page`), tranche par tranche, calculé par le
    # MÊME moteur (`ActivityDays#activity_feed_scope`, `activity_slice`,
    # `build_days` avec `fold_ancestors` et le pointage de la tranche,
    # `EventCursor`) : `Event.visible_to` borne au hub courant ET à l'accès projet
    # (un projet sur invitation dont je ne suis pas n'y passe jamais).
    #
    # Filtres : project_id, person_id (validé contre les membres du hub, comme en
    # v1), q (titre de l'élément, nom du projet, nom de l'acteur). La tranche
    # suivante se demande avec le curseur rendu dans `suite`, les mêmes filtres.
    class MyHubActivitiesController < BaseController
      include ActivityDays
      include EventCursor

      PAGE_LIMIT = ::ActivityController::PAGE_LIMIT

      before_action -> { require_scope!(:projecto) }

      def show
        hub = Current.hub
        projets = ActiviteDuHub.projets_filtrables(Current.user, hub)
        personnes = hub.users.par_nom.to_a
        # Un filtre n'est pris que s'il est scalaire : `project_id[]=1` serait un tableau.
        project_id = scalaire(:project_id)
        person_id = scalaire(:person_id)
        person_id = nil unless person_id && personnes.any? { |u| u.id.to_s == person_id.to_s }
        q = params[:q].to_s.strip

        scope = after_event_cursor(activity_feed_scope(hub: hub, project_id: project_id, person_id: person_id, q: q))
        evenements = activity_slice(scope, limit: PAGE_LIMIT)
        suite = next_event_cursor(evenements, PAGE_LIMIT)
        jours = build_days(evenements, fold_ancestors: true,
                           pointages: activity_pointages(evenements, suite, hub: hub, person: person_id, project: project_id, q: q))
        vue = ActiviteDuHub.new(hub, jours: jours, suite: suite, continuation: continuation_of?(jours),
                                projets: projets, personnes: personnes,
                                filtres: { project_id: project_id&.to_i, person_id: person_id&.to_i, q: q })
        render json: { hub_activity: vue.as_json }
      end

      private

      def scalaire(cle)
        valeur = params[cle]
        valeur.is_a?(String) || valeur.is_a?(Integer) ? valeur.to_s.presence : nil
      end
    end
  end
end
