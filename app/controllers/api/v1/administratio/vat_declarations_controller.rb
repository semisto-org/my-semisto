module Api
  module V1
    module Administratio
      # TVA (priorité 5) — les dépôts inscrits, mêmes gestes que l'écran TVA :
      # la liste, inscrire le dépôt d'un trimestre (grilles du jour figées),
      # noter le paiement, retirer une inscription erronée (admins du hub pour
      # l'écriture).
      class VatDeclarationsController < BaseController
        before_action :require_api_admin!, only: %i[create update destroy]
        before_action :set_declaration, only: %i[update destroy]

        # GET /administratio/vat-declarations[?structure_id=]
        def index
          scope = current_hub.vat_declarations.recent_first
          scope = scope.where(structure_id: params[:structure_id]) if params[:structure_id].present?
          render json: VatDeclarationResource.new(scope).serialize
        end

        # POST /administratio/vat-declarations {structure_id, quarter: "2026-T3", filed_on, restitution, notes,
        # grids} — `grids` : un dépôt fait hors My Semisto, grilles en cents telles que déposées.
        def create
          quarter = VatReturn::Quarter.from_key(params[:quarter])
          return render_error("invalid_quarter", :unprocessable_content) unless quarter
          structure = current_hub.structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
          filed_on = params[:filed_on].present? ? Date.iso8601(params[:filed_on].to_s) : Date.current
          filed_grids = params[:grids].presence && params.require(:grids).permit(*VatReturn::GRIDS, "71", "72").to_h
          return render_error("invalid_grids", :unprocessable_content) if filed_grids && filed_grids.values.any? { Integer(_1.to_s, exception: false).nil? }
          declaration = VatDeclaration.file!(VatReturn.new(current_hub, quarter, structure: structure),
                                             filed_on: filed_on, notes: params[:notes], filed_grids: filed_grids,
                                             restitution: ActiveModel::Type::Boolean.new.cast(params[:restitution]))
          render json: VatDeclarationResource.new(declaration).serialize, status: :created
        rescue Date::Error
          render_error("invalid_date", :unprocessable_content, param: "filed_on")
        end

        def update
          @declaration.update!(params.permit(:paid_on, :notes))
          render json: VatDeclarationResource.new(@declaration).serialize
        end

        def destroy
          @declaration.destroy!
          head :no_content
        end

        private

        def set_declaration = @declaration = current_hub.vat_declarations.find(params[:id])
      end
    end
  end
end
