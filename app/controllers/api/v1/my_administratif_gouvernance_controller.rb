module Api
  module V1
    # v2 : les Assemblées générales et la Gouvernance d'Administratif en React
    # (`/app/administratif/assemblees` et `/app/administratif/gouvernance`), les
    # jumeaux des écrans v1 `Administratio::GeneralAssembliesController#index` et
    # `Administratio::GovernanceController#show` / `#confirm_ubo`.
    #
    # Les autres gestes passent par l'API existante, qui appelle les mêmes
    # méthodes de modèle que la v1 : `/administratio/general_assemblies` (créer,
    # modifier, documents, supprimer) et `/administratio/mandates` (inscrire,
    # corriger, clore, supprimer une erreur de saisie : admins du hub).
    #
    # Même garde que la v1 : le scope `administratio`, rien hors du hub courant.
    # Inscrire la confirmation UBO engage l'association : admins du hub, comme en v1.
    class MyAdministratifGouvernanceController < Administratio::BaseController
      include ::Administratio::EcranV2

      before_action :require_api_admin!, only: :confirmer_ubo

      def assemblees
        structure = structure_demandee
        vue = ::Administratio::AssembleesVue.new(hub: current_hub, structure: structure)
        render json: { administratif_assemblees: cadre(structure, exercice_demande).merge(vue.as_json) }
      end

      # La gouvernance regarde toujours UNE structure : celle demandée, sinon la
      # structure par défaut du hub (v1 `set_structure_filter(required: true)`).
      def gouvernance
        render json: { administratif_gouvernance: corps_gouvernance }
      end

      # Le registre UBO a été confirmé (ou mis à jour) sur MyMinfin : on garde
      # cette date, et le rappel repart pour un an (v1 `confirm_ubo`).
      def confirmer_ubo
        date = begin
          params[:confirmed_on].presence&.to_date || Date.current
        rescue Date::Error
          nil
        end
        return render_error("invalid", :unprocessable_content, messages: [ I18n.t("administratio.governance.ubo_bad_date") ]) unless date
        structure_gouvernee.update!(ubo_confirmed_on: date)
        render json: { administratif_gouvernance: corps_gouvernance }
      end

      private

      def structure_gouvernee
        @structure_gouvernee ||= structure_demandee || Structure.default_for(current_hub)
      end

      def corps_gouvernance
        structure = structure_gouvernee
        admin = Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? || false
        vue = ::Administratio::GouvernanceVue.new(hub: current_hub, structure: structure, admin: admin)
        cadre(structure, exercice_demande).merge(vue.as_json)
      end
    end
  end
end
