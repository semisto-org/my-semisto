module Api
  module V1
    # v2 : « L'essentiel » du hub (`ActivityController#index` en v1), pour
    # `Essentiel` en React. Même calcul que l'écran (`Reports::ActivityDigest`,
    # borné au hub courant et à l'accès projet par `Recording.visible_to`), mêmes
    # filtres : la période (7, 14 ou 30 jours, 7 sinon), un projet que JE peux lire
    # (`ActiviteDuHub.projets_filtrables`, comme les choix du sélecteur v1) et une
    # personne du hub. Un projet fermé pour moi ou une personne d'ailleurs est
    # ignoré, comme en v1 (le filtre se vide), jamais honoré.
    class MyHubEssentielsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        hub = Current.hub
        projects = ActiviteDuHub.projets_filtrables(Current.user, hub)
        people = hub.users.par_nom.to_a
        project = projects.detect { |p| p.id.to_s == scalaire(:project_id) }
        person = people.detect { |u| u.id.to_s == scalaire(:person_id) }
        digest = Reports::ActivityDigest.new(user: Current.user, hub: hub, period: scalaire(:period),
                                             project: project&.id, person: person&.id)
        render json: {
          hub_essentiel: EssentielDeLaPeriode.new(digest).as_json.merge(
            filtres: { project_id: project&.id, person_id: person&.id },
            projets: projects.map { |p| { id: p.id, name: p.name, pole: ActiviteDuProjet.pole(p.pole) } },
            personnes: people.map { |u| { id: u.id, name: u.display_name } }
          )
        }
      end

      private

      # Un filtre n'est pris que s'il est scalaire : `period[]=7` serait un tableau.
      def scalaire(key)
        value = params[key]
        value.is_a?(String) || value.is_a?(Integer) ? value.to_s.presence : nil
      end
    end
  end
end
