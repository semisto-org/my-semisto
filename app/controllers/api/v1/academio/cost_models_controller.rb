module Api
  module V1
    module Academio
      # Parité — le MODÈLE DE COÛTS d'un type d'activité (2026-11-04), jumeau de
      # `::Academio::TypeCostModelsController` : grant `academio`, même méthode
      # du modèle (`TrainingType#save_cost_model!`).
      class CostModelsController < BaseController
        def show = render(json: { cost_model: PriceEstimate.for_type(find_type) })

        def update
          type = find_type
          type.save_cost_model!(params.permit(:participants, :margin_percent, :practiced_price_euros, :practiced_price_incl_vat_cents, lines: %i[kind label per quantity unit_euros unit_cents]))
          render json: { cost_model: PriceEstimate.for_type(type.reload) }
        end

        private

        def find_type = Current.hub.training_types.find(params[:type_id])
      end
    end
  end
end
