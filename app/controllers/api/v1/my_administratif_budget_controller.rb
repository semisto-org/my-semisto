module Api
  module V1
    # v2 (A22) : le BUDGET ANNUEL d'une structure (`/app/administration/budget`),
    # jumeau de l'écran v1 `Administratio::BudgetsController` et de ses lignes :
    # le lire contre le réalisé, le créer (vide ou pré-rempli du réalisé de
    # l'année d'avant), en ajuster les lignes et les notes tant qu'il est un
    # brouillon, noter l'approbation de l'AG ou la retirer.
    #
    # La garde est celle de la lentille (scope `administratio`, jeton ∩ grant
    # dans ce hub), comme en v1 ; approuver et retirer l'approbation engagent
    # l'association : admins du hub (`require_api_admin!`, 403 `forbidden`),
    # comme `require_hub_admin!` en v1. Un budget ou une ligne d'un autre hub
    # donne 404 ; une structure d'un autre hub ne sélectionne rien (la
    # structure par défaut du hub). Un geste refusé par le modèle (budget
    # approuvé, pôle d'un autre hub, AG d'une autre structure) donne 422 avec
    # son code ; un montant illisible donne 422 `invalid_amount`.
    class MyAdministratifBudgetController < MyAdministratifController
      before_action :set_budget, only: %i[notes approuver retirer_approbation ajouter_ligne]
      before_action :set_ligne, only: %i[modifier_ligne retirer_ligne]
      before_action :require_api_admin!, only: %i[approuver retirer_approbation]

      rescue_from ActiveRecord::RecordInvalid do |e|
        code = e.record.errors.details[:base].map { |d| d[:error] }.first || "invalid"
        render_error(code.to_s, :unprocessable_content, messages: e.record.errors.full_messages)
      end

      # GET /my/administratif/budget?structure_id=&annee=
      def show
        structure = structure_demandee || ::Structure.default_for(current_hub)
        return render_error("no_structure", :not_found) unless structure
        @budget = ::Budget.for(structure, annee_du_budget)
        render json: { administratif_budget: cadre(structure, exercice_demande).merge(vue.as_json) }
      end

      # POST /my/administratif/budget {structure_id, annee, preremplir}
      # Créer le budget de l'année : vide, ou pré-rempli du réalisé de l'année
      # d'avant. Sur un brouillon existant, `preremplir` remplace ses lignes.
      # Écrire vise la structure nommée : une structure inconnue de ce hub donne
      # 404 (jamais la structure par défaut, dont on écraserait le brouillon).
      # Un budget qui existe déjà ne se « crée » pas une seconde fois.
      def creer
        structure = params[:structure_id].present? ? structure_demandee : ::Structure.default_for(current_hub)
        return render_error("not_found", :not_found) unless structure
        @budget = ::Budget.for(structure, annee_du_budget)
        if ActiveModel::Type::Boolean.new.cast(params[:preremplir])
          @budget.prefill!
          repondre(t("prefilled", year: @budget.year - 1))
        elsif @budget.persisted?
          render_error("already_exists", :unprocessable_content, budget_id: @budget.id,
                       messages: [ I18n.t("administratif.budget.existe_deja", annee: @budget.year) ])
        else
          @budget.save!
          repondre(t("created"))
        end
      end

      # PATCH /my/administratif/budget/:id {notes} : seulement un brouillon, comme l'écran v1.
      def notes
        return refuser_approuve unless @budget.draft?
        @budget.update!(notes: params[:notes].to_s)
        repondre(t("saved"))
      end

      # PATCH /my/administratif/budget/:id/approbation {assemblee_id} : une AG de ce hub
      # (et, par le modèle, de la structure du budget).
      def approuver
        @budget.approve!(current_hub.general_assemblies.find_by(id: params[:assemblee_id].presence))
        repondre(t("approved"))
      end

      # DELETE /my/administratif/budget/:id/approbation
      def retirer_approbation
        @budget.withdraw_approval!
        repondre(t("approval_withdrawn"))
      end

      # POST /my/administratif/budget/:id/lignes {sens, pole_id, categorie, montant}
      def ajouter_ligne
        attrs = attributs_ligne(montant_exige: true)
        return if performed?
        ligne = @budget.lines.build(attrs)
        ligne.position = @budget.lines.maximum(:position).to_i + 1
        ligne.save!
        repondre(t("line_added"), ligne: ligne.id)
      end

      # PATCH /my/administratif/budget/lignes/:id {montant, sens, pole_id, categorie} : les clés envoyées.
      def modifier_ligne
        attrs = attributs_ligne(montant_exige: false)
        return if performed?
        @ligne.update!(attrs)
        repondre(t("line_saved"), ligne: @ligne.id)
      end

      # DELETE /my/administratif/budget/lignes/:id
      def retirer_ligne
        return refuser_approuve unless @ligne.destroy
        repondre(t("line_removed"))
      end

      private

      def t(cle, **) = I18n.t("administratio.budgets.#{cle}", **)

      def set_budget = @budget = current_hub.budgets.includes(:structure).find(params[:id])

      def set_ligne
        @ligne = ::BudgetLine.joins(:budget).where(budgets: { hub_id: current_hub.id }).find(params[:id])
        @budget = @ligne.budget
      end

      # L'année du budget : `annee` (ou `year`, le nom v1 que portent les liens de
      # l'échéancier) quand elle est valable, sinon l'exercice regardé, sinon
      # l'année en cours (comme `set_budget` en v1).
      def annee_du_budget
        annee = (params[:annee].presence || params[:year]).to_i
        annee.between?(2001, 2199) ? annee : (exercice_demande || Date.current.year)
      end

      # Seules les clés envoyées changent. Le montant se lit comme partout
      # (`MontantSaisi`) : « 1.234 » ou « 12,345 » ne s'arrondissent pas, ils se refusent.
      def attributs_ligne(montant_exige:)
        p = params.permit(:sens, :pole_id, :categorie, :montant)
        attrs = {}
        attrs["kind"] = p[:sens] if p.key?(:sens)
        attrs["pole_id"] = p[:pole_id].presence if p.key?(:pole_id)
        attrs["category"] = p[:categorie] if p.key?(:categorie)
        if p.key?(:montant) || montant_exige
          cents = ::MontantSaisi.cents(p[:montant])
          if cents.nil? || cents.negative?
            render_error("invalid_amount", :unprocessable_content, messages: [ I18n.t("administratif.budget.montant_illisible") ])
            return
          end
          attrs["amount_cents"] = cents
        end
        attrs
      end

      def refuser_approuve
        render_error("budget_approved", :unprocessable_content, messages: [ I18n.t("activerecord.errors.messages.budget_approved") ])
      end

      def admin? = @admin ||= Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? == true

      def vue = ::Administratio::BudgetVue.new(hub: current_hub, structure: @budget.structure, budget: @budget, admin: admin?)

      def repondre(message, ligne: nil)
        @budget = ::Budget.includes(lines: :pole).find(@budget.id)
        render json: { budget: vue.as_json, message: message, ligne_id: ligne }
      end
    end
  end
end
