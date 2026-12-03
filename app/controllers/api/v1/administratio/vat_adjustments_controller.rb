module Api
  module V1
    module Administratio
      # TVA (2026-10-22) — les régularisations d'un trimestre (grilles 61/62),
      # mêmes gestes que l'écran TVA (admins du hub pour l'écriture).
      class VatAdjustmentsController < BaseController
        before_action :require_api_admin!, only: %i[create destroy]

        # GET /administratio/vat-adjustments[?structure_id=&quarter=2026-T3]
        def index
          scope = current_hub.vat_adjustments.order(:year, :quarter, :id)
          scope = scope.where(structure_id: params[:structure_id]) if params[:structure_id].present?
          if (quarter = VatReturn::Quarter.from_key(params[:quarter]))
            scope = scope.for_quarter(quarter)
          end
          render json: VatAdjustmentResource.new(scope).serialize
        end

        # POST /administratio/vat-adjustments {structure_id, quarter: "2026-T3", grid: "61"|"62", amount_cents, reason}
        def create
          quarter = VatReturn::Quarter.from_key(params[:quarter])
          return render_error("invalid_quarter", :unprocessable_content) unless quarter
          # Une structure nommée doit être du hub (404 sinon) ; sans structure, celle par défaut.
          structure = params[:structure_id].present? ? current_hub.structures.find(params[:structure_id]) : Structure.default_for(current_hub)
          adjustment = current_hub.vat_adjustments.create!(
            structure: structure, year: quarter.year, quarter: quarter.number, grid: params[:grid].to_s,
            amount_cents: params[:amount_cents], reason: params[:reason].to_s, created_by: Current.user
          )
          render json: VatAdjustmentResource.new(adjustment).serialize, status: :created
        end

        # Un trimestre d'un exercice clôturé : 422 fiscal_year_closed.
        def destroy
          adjustment = current_hub.vat_adjustments.find(params[:id])
          return render_undeletable(adjustment) unless adjustment.destroy
          head :no_content
        end
      end
    end
  end
end
