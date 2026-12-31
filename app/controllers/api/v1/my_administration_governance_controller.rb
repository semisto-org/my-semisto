module Api
  module V1
    # v2 : les Assemblées générales et la Gouvernance d'Administratif en React
    # (`/app/administration/assemblies` et `/app/administration/governance`), les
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
    class MyAdministrationGovernanceController < Administratio::BaseController
      include ::Administratio::ScreenV2

      before_action :require_api_admin!, only: :confirm_ubo

      def assemblies
        structure = requested_structure
        view = ::Administratio::AssembliesView.new(hub: current_hub, structure: structure)
        render json: { administration_assemblies: framed(structure, requested_fiscal_year).merge(view.as_json) }
      end

      # La gouvernance regarde toujours UNE structure : celle demandée, sinon la
      # structure par défaut du hub (v1 `set_structure_filter(required: true)`).
      def governance
        render json: { administration_governance: governance_body }
      end

      # Le registre UBO a été confirmé (ou mis à jour) sur MyMinfin : on garde
      # cette date, et le rappel repart pour un an (v1 `confirm_ubo`).
      def confirm_ubo
        # Une structure inconnue (ou d'un autre hub) n'est pas confirmée à la
        # place d'une autre : 404, sans repli sur la structure par défaut.
        structure = params[:structure_id].present? ? requested_structure : Structure.default_for(current_hub)
        raise ActiveRecord::RecordNotFound unless structure
        @governed_structure = structure
        # AAAA-MM-JJ strict (Date.parse devinerait « 3 ») ; une confirmation
        # ne se date pas dans le futur.
        date = begin
          params[:confirmed_on].present? ? Date.iso8601(params[:confirmed_on].to_s) : Date.current
        rescue Date::Error
          nil
        end
        reason = if date.nil? then :ubo_bad_date
        elsif date > Date.current then :ubo_future_date
        end
        return render_error("ubo_bad_date", :unprocessable_content, messages: [ I18n.t("administratio.governance.#{reason}") ]) if reason
        governed_structure.update!(ubo_confirmed_on: date)
        render json: { administration_governance: governance_body }
      end

      private

      def governed_structure
        @governed_structure ||= requested_structure || Structure.default_for(current_hub)
      end

      def governance_body
        structure = governed_structure
        admin = Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? || false
        return framed(nil, requested_fiscal_year).merge(::Administratio::GovernanceView.without_structure(admin: admin)) unless structure
        view = ::Administratio::GovernanceView.new(hub: current_hub, structure: structure, admin: admin)
        framed(structure, requested_fiscal_year).merge(view.as_json)
      end
    end
  end
end
