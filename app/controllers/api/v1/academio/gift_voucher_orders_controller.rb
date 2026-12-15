module Api
  module V1
    module Academio
      # 2026-12-15 : les gestes de l'équipe sur une commande entreprise de
      # bons-cadeaux, grant `academio`.
      #   invoice : émettre (à nouveau) la facture et l'envoyer, une fois corrigé
      #             ce qui la bloquait (`erreur_facture`) ; idempotent ;
      #   cancel  : annuler une commande non payée (bons annulés, brouillon de
      #             facture supprimé ; une facture émise se crédite dans
      #             l'Administratif). 409 `gift_voucher_order_paid` sinon.
      class GiftVoucherOrdersController < BaseController
        def invoice
          order = find_order
          return render_error("gift_voucher_order_cancelled", :conflict) if order.cancelled?

          order.invoice!(Current.user)
          render json: { commande: AcademyGiftVouchersResource.order(order.reload) }
        end

        def cancel
          order = find_order
          order.cancel!
          render json: { commande: AcademyGiftVouchersResource.order(order.reload) }
        rescue GiftVoucherOrder::Refused
          render_error("gift_voucher_order_paid", :conflict)
        end

        private

        def find_order = Current.hub.gift_voucher_orders.find(params[:id])
      end
    end
  end
end
