module Api
  module V1
    # v2 : « Réglages › Codes promo » de l'Academy en React
    # (`/app/academy/reglages/codes-promo`), dans le hub courant. Les mêmes
    # lectures que l'écran v1 (`Academio::PromoCodesController#index`) : les codes
    # du hub, actifs d'abord puis les plus récents, avec leurs activités et le
    # nombre d'inscriptions (non annulées) qui les ont servis. Même garde que la
    # v1 : le scope `academio`, relu à chaque requête.
    class MyAcademyCodesPromoController < Academio::BaseController
      def index
        codes = Current.hub.promo_codes.includes(:activities).order(active: :desc, created_at: :desc).to_a
        utilisations = Participant.where(promo_code_id: codes.map(&:id)).where.not(status: "cancelled")
                                  .group(:promo_code_id).count

        render json: AcademyCodesPromoResource.new(AcademyCodesPromoResource::Page.new(codes: codes, utilisations: utilisations)).serialize
      end
    end
  end
end
