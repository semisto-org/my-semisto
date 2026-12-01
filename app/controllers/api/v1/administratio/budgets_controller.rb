module Api
  module V1
    module Administratio
      # Audit comptable (priorité 6) — le budget annuel d'une structure, mêmes
      # gestes que l'écran Budget : lire (avec le réalisé ligne par ligne), créer
      # (vide ou pré-rempli du réalisé de l'année d'avant), noter l'approbation
      # de l'AG (admins du hub), retirer un brouillon.
      class BudgetsController < BaseController
        before_action :require_api_admin!, only: %i[approve withdraw_approval]
        before_action :set_budget, except: %i[index create]

        # GET /administratio/budgets[?structure_id=&year=]
        def index
          scope = current_hub.budgets.includes(:lines).recent_first
          scope = scope.where(structure_id: params[:structure_id]) if params[:structure_id].present?
          scope = scope.where(year: params[:year]) if params[:year].present?
          render json: BudgetResource.new(scope).serialize
        end

        def show = render_budget

        def create
          structure = params[:structure_id].present? ? current_hub.structures.find(params[:structure_id]) : Structure.default_for(current_hub)
          @budget = Budget.for(structure, params.require(:year).to_i)
          return render_error("already_exists", :unprocessable_content, budget_id: @budget.id) if @budget.persisted?
          @budget.notes = params[:notes].to_s if params.key?(:notes)
          ActiveModel::Type::Boolean.new.cast(params[:prefill]) ? @budget.prefill! : @budget.save!
          render_budget(:created)
        end

        def update
          @budget.update!(params.permit(:notes))
          render_budget
        end

        def destroy
          return render_error("budget_approved", :unprocessable_content) unless @budget.destroy
          head :no_content
        end

        # Remplace les lignes du brouillon par le réalisé de l'année d'avant.
        def prefill
          @budget.prefill!
          render_budget
        end

        def approve
          @budget.approve!(current_hub.general_assemblies.find(params.require(:approved_by_assembly_id)))
          render_budget
        end

        def withdraw_approval
          @budget.withdraw_approval!
          render_budget
        end

        private

        def set_budget = @budget = current_hub.budgets.find(params[:id])

        def render_budget(status = :ok)
          render json: BudgetResource.new(@budget.reload, params: { comparison: true }).serialize, status: status
        end
      end
    end
  end
end
