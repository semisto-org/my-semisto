module Api
  module V1
    module HubSettings
      # Les BONS Semos du hub (epic #826 phase 7, ISC-1607) : les lire, marquer
      # un bon remis, annuler un bon non remis (l'achat est contre-passé, le
      # stock rendu). Le miroir des boutons de Réglages › Débouchés Semos.
      class SemosRedemptionsController < BaseController
        def index
          scope = current_hub.semos_redemptions.includes(:member, outlet: :pole).recent_first
          scope = scope.where(status: params[:status]) if SemosRedemption::STATUSES.include?(params[:status])
          render json: { semos_redemptions: scope.limit(200).map { redemption_json(_1) } }
        end

        def honor = act { Semos::Purchase.honor!(_1, actor: Current.user) }
        def cancel = act { Semos::Purchase.cancel!(_1, actor: Current.user) }

        private

        def act
          redemption = current_hub.semos_redemptions.find(params[:id])
          yield redemption
          render json: { semos_redemption: redemption_json(redemption.reload) }
        rescue Semos::Ledger::Error => e
          render_error("not_pending", :unprocessable_content, messages: [ e.message ])
        end

        def redemption_json(voucher)
          { id: voucher.id, code: voucher.code, status: voucher.status, outlet_id: voucher.outlet_id, title: voucher.title,
            pole: voucher.outlet.pole.label, member_id: voucher.member_id, member: voucher.member.name,
            quantity: voucher.quantity, unit_price_cents: voucher.unit_price_cents, amount_cents: voucher.amount_cents,
            created_at: voucher.created_at, honored_at: voucher.honored_at, cancelled_at: voucher.cancelled_at }
        end
      end
    end
  end
end
