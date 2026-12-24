module Api
  module V1
    module Projects
      # Parité — le CALCUL DU PRIX d'une session Academy (2026-11-04), jumeau de
      # `Trainings::PriceEstimatesController`. Mêmes méthodes du modèle
      # (`Project#save_price_estimate!`, `#apply_price_estimate!`), mêmes chiffres
      # (`PriceEstimate#as_json`). Même garde que les Réglages : l'appartenance au projet.
      class PriceEstimatesController < Api::V1::BaseController
        before_action -> { require_scope!(:projecto) }
        before_action :set_activity

        def show = render(json: { price_estimate: @activity.price_estimate_view })

        def update
          @activity.save_price_estimate!(params.permit(:participants, :margin_percent, :practiced_price_euros, :practiced_price_incl_vat_cents, lines: %i[id kind label per quantity unit_euros unit_cents]))
          render json: { price_estimate: @activity.reload.price_estimate_view }
        end

        def destroy
          @activity.update!(price_estimate: {})
          render json: { price_estimate: @activity.reload.price_estimate_view }
        end

        def apply
          estimate = @activity.apply_price_estimate!(creator: Current.user)
          return render_error("price_estimate_incomplete", :unprocessable_entity) unless estimate

          base = @activity.reload.base_tariff
          render json: { price_estimate: @activity.price_estimate_view,
                         applied: { price_cents: base&.price_cents.to_i, vat_rate: @activity.vat_rate } }
        end

        private

        def set_activity
          return if performed?

          @activity = accessible_projects.active.where(kind: "academy", is_template: false).find(params[:project_id])
        end
      end
    end
  end
end
