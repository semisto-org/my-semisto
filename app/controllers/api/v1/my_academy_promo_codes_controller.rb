module Api
  module V1
    # v2 : « Réglages › Codes promo » de l'Academy en React
    # (`/app/academy/settings/promo-codes`), dans le hub courant. Les mêmes
    # lectures que l'écran v1 (`Academio::PromoCodesController#index`) : les codes
    # du hub, actifs d'abord puis les plus récents, avec leurs activités et le
    # nombre d'inscriptions (non annulées) qui les ont servis. Même garde que la
    # v1 : le scope `academio`, relu à chaque requête. Le formulaire d'un code
    # (`nouveau`, `show`) se lit ici ; ses écritures passent par `POST`, `PATCH` et
    # `DELETE /api/v1/academio/promo_codes`. Un code d'un autre hub n'existe pas : 404.
    class MyAcademyPromoCodesController < Academio::BaseController
      def index
        codes = Current.hub.promo_codes.includes(:activities).order(active: :desc, created_at: :desc).to_a
        uses = Participant.where(promo_code_id: codes.map(&:id)).where.not(status: "cancelled")
                                  .group(:promo_code_id).count

        render json: AcademyPromoCodesResource.new(AcademyPromoCodesResource::Page.new(codes: codes, utilisations: uses)).serialize
      end

      # Le formulaire d'un code (nouveau, ou existant dans CE hub : 404 sinon).
      def nouveau
        render json: formulaire(nil)
      end

      def show
        form_json = formulaire(Current.hub.promo_codes.includes(:promo_code_activities).find(params[:id]))
        render json: form_json
      end

      private

      # Les activités proposables sont celles de la v1 : les sessions actives du hub, hors modèles.
      def formulaire(code)
        activities = Current.hub.projects.active.where(kind: "academy", is_template: false).order(:name).to_a
        page = AcademyPromoCodeResource::Page.new(code: code, utilisations: code&.uses_count.to_i, activites: activities)
        AcademyPromoCodeResource.new(page).serialize
      end
    end
  end
end
