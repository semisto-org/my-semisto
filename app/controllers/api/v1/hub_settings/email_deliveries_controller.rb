module Api
  module V1
    module HubSettings
      # Le journal des emails envoyés (2026-10-27), miroir de l'écran
      # Réglages du hub › Emails envoyés. Mêmes filtres, même périmètre
      # (`EmailDelivery.for_hub`), jamais le contenu.
      class EmailDeliveriesController < BaseController
        def index
          scope = EmailDelivery.for_hub(current_hub).search(params[:q])
          status = params[:status].presence_in(EmailDelivery::STATUSES)
          scope = scope.where(status: status) if status
          scope = scope.sign_in if params[:kind] == "sign_in"
          page = [ params[:page].to_i, 1 ].max

          rows = scope.recent_first.offset((page - 1) * EmailDelivery::PER_PAGE).limit(EmailDelivery::PER_PAGE + 1).to_a
          render json: {
            email_deliveries: rows.first(EmailDelivery::PER_PAGE).map { |d|
              { id: d.id, created_at: d.created_at, recipient: d.recipient, kind: d.kind,
                kind_label: d.kind_label, sign_in: d.sign_in?, status: d.status,
                reason: d.reason, error_message: d.error_message, message_id: d.message_id }
            },
            page: page, more: rows.size > EmailDelivery::PER_PAGE
          }
        end
      end
    end
  end
end
