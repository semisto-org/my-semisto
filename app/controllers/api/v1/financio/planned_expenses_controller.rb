module Api
  module V1
    module Financio
      # ISC-1546 — « Signaler une dépense prévue », la seule écriture de la lentille
      # Finances, ouverte à l'API (parité interface ↔ API, 2026-10-05). Tout porteur
      # du droit `financio` annonce une dépense qu'il s'apprête à engager ; elle
      # entre aussitôt dans la trésorerie projetée. Le montant se saisit TVA
      # COMPRISE (`amount_excl_vat_euros`, comme le formulaire, ou en cents) et est
      # rangé à taux 0 : c'est Administratif qui posera la vraie ventilation.
      #
      # Construction par `Expense.build_planned` — la même que l'écran. Retrait :
      # l'AUTEUR seulement, tant que la dépense est encore « prévue »
      # (`Expense.planned_by`) ; sinon 404, la dépense n'est pas à lui de retirer.
      class PlannedExpensesController < BaseController
        def create
          expense = Expense.build_planned(
            hub: current_hub, requested_by: Current.user, attributes: planned_params,
            structure_id: params[:structure_id], pole_id: params[:pole_id]
          )
          expense.save!
          render json: ExpenseResource.new(expense).serialize, status: :created
        end

        def destroy
          current_hub.expenses.planned_by(Current.user).find(params[:id]).destroy!
          head :no_content
        end

        private

        def planned_params
          params.permit(:name, :amount_excl_vat_euros, :amount_excl_vat_cents, :payment_date, :category)
        end
      end
    end
  end
end
