module Api
  module V1
    # v2 : les « Types d'activité » de l'Academy en React (`/app/academy/types`),
    # dans le hub courant : le catalogue, la fiche d'un type, son workflow et
    # sa page (ses sessions).
    #
    # Les lectures des écrans v1 `Academio::TypesController` (index, edit),
    # `Academio::WorkflowsController#show` et `Academio::ActivitiesController#show`,
    # avec leur garde : le scope `academio`
    # (`Academio::BaseController`), soit le jeton ∩ le grant réel de la personne
    # DANS ce hub, relu à chaque requête ; sans lui, 403 `insufficient_scope`.
    # Un type d'un autre hub n'existe pas : 404 (`Current.hub.training_types`).
    #
    # Les écritures passent par les routes qui existaient déjà
    # (`POST /academio/types`, `PATCH`/`DELETE /academio/types/:id`) : rien
    # n'est rouvert ici.
    class MyAcademyTypesController < Academio::BaseController
      def index
        render json: AcademyTypesResource.new(catalogue).serialize
      end

      # Le formulaire de création, pré-rempli comme l'écran v1 `new` : la
      # première couleur que le hub n'a pas encore prise, sinon la dernière.
      def new
        prises = Current.hub.training_types.pluck(:color)
        type = Current.hub.training_types.new(color: (TrainingType::COLORS - prises).first || TrainingType::COLORS.last)
        render json: AcademyTypeNouveauResource.new(Nouveau.new(type, Contact.animateurs_proposables(Current.hub, []).to_a)).serialize
      end

      def show
        render json: AcademyTypeResource.new(fiche(find_type)).serialize
      end

      def workflow
        render json: AcademyTypeWorkflowResource.new(find_type).serialize
      end

      # La page de l'activité (v1 `Academio::ActivitiesController#show`) : ses
      # sessions que la personne peut ouvrir, ses prochaines séances.
      def sessions
        type = find_type
        accueil = ::Academio::AccueilActivites.new(user: Current.user, hub: Current.hub, type: type)
        render json: AcademyTypeSessionsResource.new(PageSessions.new(type, accueil, type.workflow_steps.count)).serialize
      end

      # Le modèle de coûts du type (v1 `Academio::TypeCostModelsController`, le
      # calculateur de `types/:id/edit`) : les entrées et les résultats du
      # calcul. L'écriture passe par `PATCH /academio/types/:type_id/cost_model`.
      def couts
        render json: AcademyTypeCoutsResource.new(find_type).serialize
      end

      private

      def find_type = Current.hub.training_types.find(params[:id])

      Catalogue = Data.define(:types, :a_venir, :etapes)
      Nouveau = Data.define(:type, :proposables)
      Fiche = Data.define(:type, :sessions_rattachees, :proposables, :etapes)
      PageSessions = Data.define(:type, :accueil, :etapes)

      # « À venir » : les sessions ni faites ni annulées que la personne peut
      # ouvrir (la définition de l'accueil v1), comptées par type.
      def catalogue
        types = Current.hub.training_types.order(:name).to_a
        a_venir = hub_academy_projects.where.not(academy_status: %w[done cancelled])
                                      .where(training_type_id: types.map(&:id))
                                      .group(:training_type_id).count
        etapes = WorkflowStep.where(training_type_id: types.map(&:id)).group(:training_type_id).count
        Catalogue.new(types, a_venir, etapes)
      end

      # Le décompte de la confirmation de suppression est celui de l'écran v1 :
      # les sessions actives du hub qui portent ce type (elles le perdront).
      def fiche(type)
        rattachees = Current.hub.projects.active
                            .where(kind: "academy", is_template: false, training_type_id: type.id).count
        Fiche.new(type, rattachees, Contact.animateurs_proposables(Current.hub, type.trainer_ids).to_a,
                  type.workflow_steps.count)
      end
    end
  end
end
