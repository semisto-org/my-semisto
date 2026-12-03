module Api
  module V1
    # v2 (A21) : les EXERCICES d'une structure (`/app/administratif/exercices`),
    # jumeaux de l'écran v1 `Administratio::FiscalYearsController` : la liste,
    # la fiche d'un exercice (bilan, contrôles, comptes annuels, annexe,
    # approbation, journal), et les mêmes gestes : clôturer, rouvrir (motif
    # exigé), compléter l'annexe, inscrire l'approbation par l'AG.
    #
    # La garde est celle de la lentille (scope `administratio`, jeton ∩ grant
    # dans ce hub), comme en v1 ; les gestes sont réservés aux admins du hub
    # (403 `admins_only`), comme `require_hub_admin!` en v1. Un exercice d'un
    # autre hub donne 404 ; une structure d'un autre hub ne sélectionne rien
    # (la structure par défaut du hub). Un geste refusé par le modèle (contrôle
    # bloquant, motif manquant, AG avant la fin de l'exercice…) donne 422 avec
    # son code et ses messages.
    class MyAdministratifExercicesController < MyAdministratifController
      before_action :set_exercice, only: %i[fiche cloturer rouvrir annexe approbation]
      before_action :exiger_admin!, only: %i[cloturer rouvrir annexe approbation]

      rescue_from ActiveRecord::RecordInvalid do |e|
        code = e.record.errors.details[:base].map { |d| d[:error] }.first || "invalid"
        render_error(code.to_s, :unprocessable_content, messages: e.record.errors.full_messages)
      end

      # GET /my/administratif/exercices?structure_id=
      def show
        structure = structure_demandee || ::Structure.default_for(current_hub)
        return render_error("no_structure", :not_found) unless structure
        cadre = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure, annee: exercice_demande).cadre
        render json: { administratif_exercices: cadre.merge(vue(structure).as_json) }
      end

      # GET /my/administratif/exercices/:id : la fiche du tiroir.
      def fiche
        render json: { exercice: vue.fiche(@exercice) }
      end

      # POST /my/administratif/exercices/:id/cloturer
      def cloturer
        return render_error("already_closed", :unprocessable_content, messages: [ I18n.t("administratif.exercices.deja_cloture") ]) if @exercice.closed?
        @exercice.close!(by: Current.user)
        repondre("flash.administratio_fiscal_years.closed")
      end

      # POST /my/administratif/exercices/:id/rouvrir {motif}
      def rouvrir
        return render_error("not_closed", :unprocessable_content, messages: [ I18n.t("administratif.exercices.pas_cloture") ]) unless @exercice.closed?
        @exercice.reopen!(by: Current.user, reason: params[:motif])
        repondre("flash.administratio_fiscal_years.reopened")
      end

      # PATCH /my/administratif/exercices/:id/annexe {annexe: {regles_evaluation, droits_engagements, informations, patrimoine: {cle: "1.234,56"}}}
      def annexe
        attrs = params.require(:annexe).permit(*::FiscalYear::ANNEX_TEXTS, patrimoine: ::FiscalYear::MANUAL_PATRIMOINE).to_h
        @exercice.update_annex!(attrs)
        render json: { exercice: vue.fiche(@exercice.reload), message: I18n.t("administratio.fiscal_years.annex_saved") }
      end

      # PATCH /my/administratif/exercices/:id/approbation {approbation: {assemblee_id, decharge_accordee, depose_le}}
      def approbation
        p = params.require(:approbation).permit(:assemblee_id, :decharge_accordee, :depose_le)
        assemblee = p[:assemblee_id].presence
        if assemblee && !current_hub.general_assemblies.exists?(id: assemblee)
          return render_error("invalid", :unprocessable_content, messages: [ I18n.t("administratif.exercices.assemblee_inconnue") ])
        end
        @exercice.record_approval!("approved_by_assembly_id" => assemblee, "discharge_granted" => ActiveModel::Type::Boolean.new.cast(p[:decharge_accordee]) == true,
                                   "filed_on" => p[:depose_le].presence)
        render json: { exercice: vue.fiche(@exercice.reload), message: I18n.t("administratio.fiscal_years.approval_saved") }
      end

      private

      def vue(structure = @exercice&.structure)
        ::Administratio::ExercicesVue.new(hub: current_hub, user: Current.user, structure: structure)
      end

      def set_exercice
        @exercice = current_hub.fiscal_years.includes(:structure).find(params[:id])
      end

      def exiger_admin!
        return if current_hub.memberships.exists?(user_id: Current.user.id, role: "admin")
        render_error("admins_only", :forbidden, messages: [ I18n.t("administratio.fiscal_years.admins_only") ])
      end

      def repondre(cle)
        @exercice.reload
        render json: { exercice: vue.fiche(@exercice), message: I18n.t(cle, label: @exercice.label) }
      end
    end
  end
end
