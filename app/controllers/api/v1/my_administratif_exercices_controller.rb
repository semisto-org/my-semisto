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
    class MyAdministratifExercicesController < MyAdministratifController
      before_action :set_exercice, only: %i[fiche cloturer rouvrir annexe approbation]
      before_action :require_api_admin!, only: %i[cloturer rouvrir annexe approbation]

      rescue_from ActiveRecord::RecordInvalid do |e|
        code = e.record.errors.details[:base].map { |d| d[:error] }.first || "invalid"
        render_error(code.to_s, :unprocessable_content, messages: e.record.errors.full_messages)
      end

      # GET /my/administration/fiscal-years?structure_id=
      def show
        structure = structure_demandee || ::Structure.default_for(current_hub)
        return render_error("no_structure", :not_found) unless structure
        cadre = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure, annee: exercice_demande).cadre
        render json: { administratif_exercices: cadre.merge(vue(structure).as_json) }
      end

      # GET /my/administration/fiscal-years/:id : la fiche du tiroir.
      def fiche
        render json: { exercice: vue.fiche(@exercice) }
      end

      # POST /my/administration/fiscal-years/:id/close
      def cloturer
        return render_error("already_closed", :unprocessable_content, messages: [ I18n.t("administratif.exercices.deja_cloture") ]) if @exercice.closed?
        @exercice.close!(by: Current.user)
        repondre("flash.administratio_fiscal_years.closed")
      end

      # POST /my/administration/fiscal-years/:id/reopen {motif}
      def rouvrir
        return render_error("not_closed", :unprocessable_content, messages: [ I18n.t("administratif.exercices.pas_cloture") ]) unless @exercice.closed?
        @exercice.reopen!(by: Current.user, reason: params[:motif])
        repondre("flash.administratio_fiscal_years.reopened")
      end

      # PATCH /my/administration/fiscal-years/:id/annex {annexe: {regles_evaluation, droits_engagements, informations, patrimoine: {cle: "1.234,56"}}}
      def annexe
        attrs = params.require(:annexe).permit(*::FiscalYear::ANNEX_TEXTS, patrimoine: ::FiscalYear::MANUAL_PATRIMOINE).to_h
        if attrs["patrimoine"].is_a?(Hash)
          illisibles = []
          attrs["patrimoine"] = attrs["patrimoine"].to_h do |cle, valeur|
            cents = valeur.blank? ? 0 : ::MontantSaisi.cents(valeur)
            illisibles << cle if cents.nil?
            [ cle, cents ]
          end
          if illisibles.any?
            return render_error("invalid_amount", :unprocessable_content, champs: illisibles,
                                messages: [ I18n.t("administratif.exercices.montant_illisible") ])
          end
        end
        @exercice.update_annex!(attrs)
        render json: { exercice: vue.fiche(@exercice.reload), message: I18n.t("administratio.fiscal_years.annex_saved") }
      end

      # PATCH /my/administration/fiscal-years/:id/approval {approbation: {assemblee_id, decharge_accordee, depose_le}}
      def approbation
        p = params.require(:approbation).permit(:assemblee_id, :decharge_accordee, :depose_le)
        assemblee = p[:assemblee_id].presence
        if assemblee && !current_hub.general_assemblies.exists?(id: assemblee)
          return render_error("invalid", :unprocessable_content, messages: [ I18n.t("administratif.exercices.assemblee_inconnue") ])
        end
        # Seules les clés envoyées changent : un PATCH partiel garde le reste.
        attrs = {}
        attrs["approved_by_assembly_id"] = assemblee if p.key?(:assemblee_id)
        attrs["discharge_granted"] = ActiveModel::Type::Boolean.new.cast(p[:decharge_accordee]) == true if p.key?(:decharge_accordee)
        attrs["filed_on"] = p[:depose_le].presence if p.key?(:depose_le)
        @exercice.record_approval!(attrs)
        render json: { exercice: vue.fiche(@exercice.reload), message: I18n.t("administratio.fiscal_years.approval_saved") }
      end

      private

      def vue(structure = @exercice&.structure)
        ::Administratio::ExercicesVue.new(hub: current_hub, structure: structure, admin: admin?)
      end

      def set_exercice
        @exercice = current_hub.fiscal_years.includes(:structure).find(params[:id])
      end

      # La même lecture que `require_api_admin!`, pour dire à l'écran quels gestes proposer.
      def admin? = @admin ||= Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? == true

      def repondre(cle)
        @exercice.reload
        render json: { exercice: vue.fiche(@exercice), message: I18n.t(cle, label: @exercice.label) }
      end
    end
  end
end
