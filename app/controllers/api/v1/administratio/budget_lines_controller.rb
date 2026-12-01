module Api
  module V1
    module Administratio
      # Priorité 6 — les lignes du budget annuel : ajouter, corriger, retirer.
      # Une ligne d'un budget approuvé ne bouge plus (422 `budget_approved`).
      class BudgetLinesController < BaseController
        # GET /administratio/budget_lines?budget_id= — les lignes seules (le réalisé
        # vient avec GET /administratio/budgets/{id}).
        def index
          budget = current_hub.budgets.find(params.require(:budget_id))
          render json: BudgetLineResource.new(budget.lines).serialize
        end

        def create
          budget = current_hub.budgets.find(params[:budget_id])
          line = budget.lines.build(line_params)
          line.position = budget.lines.maximum(:position).to_i + 1
          line.save!
          render json: BudgetLineResource.new(line).serialize, status: :created
        end

        def update
          line = find_line
          line.update!(line_params)
          render json: BudgetLineResource.new(line).serialize
        end

        def destroy
          line = find_line
          return render_error("budget_approved", :unprocessable_content) unless line.destroy
          head :no_content
        end

        private

        def find_line = BudgetLine.joins(:budget).where(budgets: { hub_id: current_hub.id }).find(params[:id])

        def line_params
          params.permit(:kind, :pole_id, :category, :amount_cents, :notes)
        end
      end
    end
  end
end
