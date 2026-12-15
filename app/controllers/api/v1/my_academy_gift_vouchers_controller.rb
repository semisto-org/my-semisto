module Api
  module V1
    # 2026-12-09, v2 : « Bons-cadeaux » de l'Academy (`/app/academy/gift-vouchers`),
    # dans le hub courant, lentille `academio` (relue à chaque requête). Ce qu'on
    # vend (les types de bon, réglables ici) et ce qui a été vendu (les bons, leur
    # état, à qui ils sont partis, combien de places ont servi), plus le lien de
    # la page publique d'achat à partager.
    class MyAcademyGiftVouchersController < Academio::BaseController
      def index
        hub = Current.hub
        kinds = hub.gift_voucher_kinds.includes(:training_type).to_a
        vouchers = hub.gift_vouchers.includes(:kind, :promo_code).newest_first.limit(500).to_a
        orders = hub.gift_voucher_orders.includes(:sales_invoice, :gift_vouchers, logo_attachment: :blob).newest_first.limit(200).to_a
        render json: AcademyGiftVouchersResource.new(
          AcademyGiftVouchersResource::Page.new(hub: hub, kinds: kinds, vouchers: vouchers, orders: orders)
        ).serialize
      end
    end
  end
end
