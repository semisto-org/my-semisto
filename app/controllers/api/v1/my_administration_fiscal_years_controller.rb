module Api
  module V1
    # v2 (A21) : les EXERCICES d'une structure (`/app/administration/fiscal-years`),
    # jumeaux de l'écran v1 `Administratio::FiscalYearsController` : la liste,
    # la fiche d'un exercice (bilan, contrôles, comptes annuels, annexe,
    # approbation, journal), et les mêmes gestes : clôturer, rouvrir (motif
    # exigé), compléter l'annexe, inscrire l'approbation par l'AG.
    #
    # La garde est celle de la lentille (scope `administratio`, jeton ∩ grant
    # dans ce hub), comme en v1 ; les gestes sont réservés aux admins du hub
    # (`require_api_admin!` : 403 `forbidden`), comme `require_hub_admin!` en v1. Un exercice d'un
    # autre hub donne 404 ; une structure d'un autre hub ne sélectionne rien
    # (la structure par défaut du hub). Un geste refusé par le modèle (contrôle
    # bloquant, motif manquant, AG avant la fin de l'exercice…) donne 422 avec
    # son code et ses messages.
    class MyAdministrationFiscalYearsController < MyAdministrationController
      before_action :set_fiscal_year, only: %i[record_sheet close reopen annex approval]
      before_action :require_api_admin!, only: %i[close reopen annex approval]

      rescue_from ActiveRecord::RecordInvalid do |e|
        code = e.record.errors.details[:base].map { |d| d[:error] }.first || "invalid"
        render_error(code.to_s, :unprocessable_content, messages: e.record.errors.full_messages)
      end

      # GET /my/administration/fiscal-years?structure_id=
      def show
        structure = requested_structure || ::Structure.default_for(current_hub)
        return render_error("no_structure", :not_found) unless structure
        frame = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: structure, year: requested_fiscal_year).framed
        render json: { administration_fiscal_years: frame.merge(view(structure).as_json) }
      end

      # GET /my/administration/fiscal-years/:id : la fiche du tiroir.
      def record_sheet
        render json: { fiscal_year: view.record_sheet(@fiscal_year) }
      end

      # POST /my/administration/fiscal-years/:id/close
      def close
        return render_error("already_closed", :unprocessable_content, messages: [ I18n.t("administratif.exercices.deja_cloture") ]) if @fiscal_year.closed?
        @fiscal_year.close!(by: Current.user)
        answer("flash.administratio_fiscal_years.closed")
      end

      # POST /my/administration/fiscal-years/:id/reopen {motif}
      def reopen
        return render_error("not_closed", :unprocessable_content, messages: [ I18n.t("administratif.exercices.pas_cloture") ]) unless @fiscal_year.closed?
        @fiscal_year.reopen!(by: Current.user, reason: params[:reason])
        answer("flash.administratio_fiscal_years.reopened")
      end

      # PATCH /my/administration/fiscal-years/:id/annex {annexe: {regles_evaluation, droits_engagements, informations, patrimoine: {cle: "1.234,56"}}}
      def annex
        attrs = params.require(:annex).permit(*::FiscalYear::ANNEX_TEXTS, patrimoine: ::FiscalYear::MANUAL_ASSETS).to_h
        if attrs["patrimoine"].is_a?(Hash)
          unreadable = []
          attrs["patrimoine"] = attrs["patrimoine"].to_h do |key, value|
            cents = value.blank? ? 0 : ::EnteredAmount.cents(value)
            unreadable << key if cents.nil?
            [ key, cents ]
          end
          if unreadable.any?
            return render_error("invalid_amount", :unprocessable_content, fields: unreadable,
                                messages: [ I18n.t("administratif.exercices.montant_illisible") ])
          end
        end
        @fiscal_year.update_annex!(attrs)
        render json: { fiscal_year: view.record_sheet(@fiscal_year.reload), message: I18n.t("administratio.fiscal_years.annex_saved") }
      end

      # PATCH /my/administration/fiscal-years/:id/approval {approbation: {assembly_id, waiver_granted, submitted_on}}
      def approval
        p = params.require(:approval).permit(:assembly_id, :waiver_granted, :submitted_on)
        assembly = p[:assembly_id].presence
        if assembly && !current_hub.general_assemblies.exists?(id: assembly)
          return render_error("invalid", :unprocessable_content, messages: [ I18n.t("administratif.exercices.assemblee_inconnue") ])
        end
        # Seules les clés envoyées changent : un PATCH partiel garde le reste.
        attrs = {}
        attrs["approved_by_assembly_id"] = assembly if p.key?(:assembly_id)
        attrs["discharge_granted"] = ActiveModel::Type::Boolean.new.cast(p[:waiver_granted]) == true if p.key?(:waiver_granted)
        attrs["filed_on"] = p[:submitted_on].presence if p.key?(:submitted_on)
        @fiscal_year.record_approval!(attrs)
        render json: { fiscal_year: view.record_sheet(@fiscal_year.reload), message: I18n.t("administratio.fiscal_years.approval_saved") }
      end

      private

      def view(structure = @fiscal_year&.structure)
        ::Administratio::FiscalYearsView.new(hub: current_hub, structure: structure, admin: admin?)
      end

      def set_fiscal_year
        @fiscal_year = current_hub.fiscal_years.includes(:structure).find(params[:id])
      end

      # La même lecture que `require_api_admin!`, pour dire à l'écran quels gestes proposer.
      def admin? = @admin ||= Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? == true

      def answer(key)
        @fiscal_year.reload
        render json: { fiscal_year: view.record_sheet(@fiscal_year), message: I18n.t(key, label: @fiscal_year.label) }
      end
    end
  end
end
