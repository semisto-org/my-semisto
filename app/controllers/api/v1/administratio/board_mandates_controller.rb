module Api
  module V1
    module Administratio
      # Gouvernance (audit comptable 2026-10-20, priorité 4) — les mandats au
      # conseil d'administration, mêmes gestes que l'écran Gouvernance : la liste
      # (lecture), inscrire, corriger ou clore un mandat, supprimer une erreur de
      # saisie (admins du hub pour l'écriture).
      class BoardMandatesController < BaseController
        before_action :require_api_admin!, only: %i[create update destroy]
        before_action :set_mandate, only: %i[update destroy]

        # GET /administratio/mandates[?structure_id=&current=true]
        def index
          scope = current_hub.board_mandates.ordered
          scope = scope.where(structure_id: params[:structure_id]) if params[:structure_id].present?
          scope = scope.current if ActiveModel::Type::Boolean.new.cast(params[:current])
          render json: BoardMandateResource.new(scope, params: { admin: admin_du_hub? }).serialize
        end

        def create
          mandate = current_hub.board_mandates.create!(mandate_params)
          render json: BoardMandateResource.new(mandate, params: { admin: true }).serialize, status: :created
        end

        def update
          @mandate.update!(mandate_params)
          render json: BoardMandateResource.new(@mandate, params: { admin: true }).serialize
        end

        def destroy
          @mandate.destroy!
          head :no_content
        end

        private

        def set_mandate = @mandate = current_hub.board_mandates.find(params[:id])

        def admin_du_hub? = Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? || false

        def mandate_params
          params.permit(:structure_id, :member_id, :full_name, :role, :starts_on, :ends_on,
                        :appointed_by_assembly_id, :published_on, :ended_on, :notes)
        end
      end
    end
  end
end
