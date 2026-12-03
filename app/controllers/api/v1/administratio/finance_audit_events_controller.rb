module Api
  module V1
    module Administratio
      # Le JOURNAL DES PIÈCES du hub (audit comptable 2026-10-20, priorité 1), en
      # lecture seule : il s'écrit tout seul, à chaque geste sur une dépense, une
      # recette ou un mouvement, et ne se réécrit jamais. Filtre par pièce
      # (`auditable_type` + `auditable_id`), par geste, par période ; l'en-tête
      # `chain` dit si la chaîne d'empreintes du hub est intacte. Une note de
      # kilométrage n'y paraît que pour qui la voit à l'écran (`visible_to`).
      class FinanceAuditEventsController < BaseController
        MAX_LIMIT = 500
        DEFAULT_LIMIT = 100
        TYPES = %w[Expense Revenue Transaction MileageClaim FiscalYear VatDeclaration].freeze

        def index
          scope = FinanceAuditEvent.visible_to(Current.user, current_hub)
          scope = scope.where(auditable_type: params[:auditable_type]) if TYPES.include?(params[:auditable_type])
          scope = scope.where(auditable_id: params[:auditable_id]) if params[:auditable_id].present?
          scope = scope.where(action: params[:event_action]) if FinanceAuditEvent::ACTIONS.include?(params[:event_action])
          scope = scope.where(created_at: Date.parse(params[:from]).beginning_of_day..) if params[:from].present?
          scope = scope.where(created_at: ..Date.parse(params[:to]).end_of_day) if params[:to].present?
          events = scope.order(sequence: :desc).offset(offset).limit(limit)
          broken = FinanceAuditEvent.verify_chain(current_hub)
          render json: JSON.parse(FinanceAuditEventResource.new(events).serialize).merge(
            "chain" => { "intact" => broken.nil?, "first_broken_sequence" => broken&.sequence }
          )
        rescue Date::Error
          render_error("invalid_date", :unprocessable_content)
        end

        def show
          event = FinanceAuditEvent.visible_to(Current.user, current_hub).find(params[:id])
          render json: FinanceAuditEventResource.new(event).serialize
        end

        private

        def limit
          return DEFAULT_LIMIT if params[:limit].blank?
          params[:limit].to_i.clamp(1, MAX_LIMIT)
        end

        def offset = [ params[:offset].to_i, 0 ].max
      end
    end
  end
end
