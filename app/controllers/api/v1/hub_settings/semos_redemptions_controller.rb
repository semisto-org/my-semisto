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

        def redemption_json(bon)
          { id: bon.id, code: bon.code, status: bon.status, outlet_id: bon.outlet_id, title: bon.title,
            pole: bon.outlet.pole.label, member_id: bon.member_id, member: bon.member.name,
            quantity: bon.quantity, unit_price_cents: bon.unit_price_cents, amount_cents: bon.amount_cents,
            created_at: bon.created_at, honored_at: bon.honored_at, cancelled_at: bon.cancelled_at }
        end
      end
    end
  end
end
