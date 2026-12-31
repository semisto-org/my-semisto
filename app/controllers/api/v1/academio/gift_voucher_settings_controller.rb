module Api
  module V1
    module Academio
      # 2026-12-15, LE PALIER DE REMISE des commandes entreprises de bons-cadeaux
      # (Academy › Réglages › Bons-cadeaux), grant `academio` : un pourcentage
      # dès un nombre de bons. Figé sur chaque commande au moment où elle naît.
      class GiftVoucherSettingsController < BaseController
        def update
          hub = Current.hub
          permitted = params.permit(:discount_threshold, :discount_percent)
          attrs = {}
          attrs[:gift_voucher_discount_threshold] = permitted[:discount_threshold].presence&.to_i if permitted.key?(:discount_threshold)
          attrs[:gift_voucher_discount_percent] = permitted[:discount_percent].to_i if permitted.key?(:discount_percent)
          hub.update!(attrs)
          render json: { discount: AcademyGiftVouchersResource.discount(hub) }
        end
      end
    end
  end
end
