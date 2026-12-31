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
    class MyAdministrationBudgetController < MyAdministrationController
      before_action :set_budget, only: %i[notes approuver remove_approval add_row]
      before_action :set_row, only: %i[edit_row remove_row]
      before_action :require_api_admin!, only: %i[approuver remove_approval]

      rescue_from ActiveRecord::RecordInvalid do |e|
        code = e.record.errors.details[:base].map { |d| d[:error] }.first || "invalid"
        render_error(code.to_s, :unprocessable_content, messages: e.record.errors.full_messages)
      end

      # GET /my/administration/budget?structure_id=&year=
      def show
        structure = requested_structure || ::Structure.default_for(current_hub)
        return render_error("no_structure", :not_found) unless structure
        @budget = ::Budget.for(structure, budget_year)
        render json: { administration_budget: cadre(structure, requested_fiscal_year).merge(vue.as_json) }
      end

      # POST /my/administration/budget {structure_id, annee, preremplir}
      # Créer le budget de l'année : vide, ou pré-rempli du réalisé de l'année
      # d'avant. Sur un brouillon existant, `preremplir` remplace ses lignes.
      # Écrire vise la structure nommée : une structure inconnue de ce hub donne
      # 404 (jamais la structure par défaut, dont on écraserait le brouillon).
      # Un budget qui existe déjà ne se « crée » pas une seconde fois.
      def creer
        structure = params[:structure_id].present? ? requested_structure : ::Structure.default_for(current_hub)
        return render_error("not_found", :not_found) unless structure
        @budget = ::Budget.for(structure, budget_year)
        if ActiveModel::Type::Boolean.new.cast(params[:preremplir])
          @budget.prefill!
          answer(t("prefilled", year: @budget.year - 1))
        elsif @budget.persisted?
          render_error("already_exists", :unprocessable_content, budget_id: @budget.id,
                       messages: [ I18n.t("administratif.budget.existe_deja", annee: @budget.year) ])
        else
          @budget.save!
          answer(t("created"))
        end
      end

      # PATCH /my/administration/budget/:id {notes} : seulement un brouillon, comme l'écran v1.
      def notes
        return refuse_approved unless @budget.draft?
        @budget.update!(notes: params[:notes].to_s)
        answer(t("saved"))
      end

      # PATCH /my/administration/budget/:id/approval {assembly_id} : une AG de ce hub
      # (et, par le modèle, de la structure du budget).
      def approuver
        @budget.approve!(current_hub.general_assemblies.find_by(id: params[:assembly_id].presence))
        answer(t("approved"))
      end

      # DELETE /my/administration/budget/:id/approval
      def remove_approval
        @budget.withdraw_approval!
        answer(t("approval_withdrawn"))
      end

      # POST /my/administration/budget/:id/lines {sens, pole_id, categorie, montant}
      def add_row
        attrs = row_attributes(amount_required: true)
        return if performed?
        row = @budget.lines.build(attrs)
        row.position = @budget.lines.maximum(:position).to_i + 1
        row.save!
        answer(t("line_added"), ligne: row.id)
      end

      # PATCH /my/administration/budget/lines/:id {montant, sens, pole_id, categorie} : les clés envoyées.
      def edit_row
        attrs = row_attributes(amount_required: false)
        return if performed?
        @row.update!(attrs)
        answer(t("line_saved"), ligne: @row.id)
      end

      # DELETE /my/administration/budget/lines/:id
      def remove_row
        return refuse_approved unless @row.destroy
        answer(t("line_removed"))
      end

      private

      def t(key, **) = I18n.t("administratio.budgets.#{key}", **)

      def set_budget = @budget = current_hub.budgets.includes(:structure).find(params[:id])

      def set_row
        @row = ::BudgetLine.joins(:budget).where(budgets: { hub_id: current_hub.id }).find(params[:id])
        @budget = @row.budget
      end

      # L'année du budget : `year` (le nom que portent aussi les liens de
      # l'échéancier) quand elle est valable, sinon l'exercice regardé, sinon
      # l'année en cours (comme `set_budget` en v1).
      def budget_year
        year = params[:year].to_i
        year.between?(2001, 2199) ? year : (requested_fiscal_year || Date.current.year)
      end

      # Seules les clés envoyées changent. Le montant se lit comme partout
      # (`EnteredAmount`) : « 1.234 » ou « 12,345 » ne s'arrondissent pas, ils se refusent.
      def row_attributes(amount_required:)
        p = params.permit(:direction, :pole_id, :categorie, :montant)
        attrs = {}
        attrs["kind"] = p[:direction] if p.key?(:direction)
        attrs["pole_id"] = p[:pole_id].presence if p.key?(:pole_id)
        attrs["category"] = p[:categorie] if p.key?(:categorie)
        if p.key?(:montant) || amount_required
          cents = ::EnteredAmount.cents(p[:montant])
          if cents.nil? || cents.negative?
            render_error("invalid_amount", :unprocessable_content, messages: [ I18n.t("administratif.budget.montant_illisible") ])
            return
          end
          attrs["amount_cents"] = cents
        end
        attrs
      end

      def refuse_approved
        render_error("budget_approved", :unprocessable_content, messages: [ I18n.t("activerecord.errors.messages.budget_approved") ])
      end

      def admin? = @admin ||= Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? == true

      def vue = ::Administratio::BudgetView.new(hub: current_hub, structure: @budget.structure, budget: @budget, admin: admin?)

      def answer(message, ligne: nil)
        @budget = ::Budget.includes(lines: :pole).find(@budget.id)
        render json: { budget: vue.as_json, message: message, row_id: ligne }
      end
    end
  end
end
