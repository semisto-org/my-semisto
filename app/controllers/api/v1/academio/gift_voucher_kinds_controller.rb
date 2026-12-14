module Api
  module V1
    module Academio
      # 2026-12-09, LES TYPES DE BON-CADEAU (Academy › Bons-cadeaux), grant
      # `academio`. Champs : `GiftVoucherKind::EDITABLE_ATTRIBUTES` ; `price_euros`
      # est le prix TVAC d'une place. Un type déjà vendu ne se supprime pas
      # (409 `gift_voucher_kind_in_use`) : on le désactive (active=false).
      class GiftVoucherKindsController < BaseController
        def create
          kind = Current.hub.gift_voucher_kinds.create!(kind_params)
          render json: { gift_voucher_kind: serialize(kind) }, status: :created
        end

        def update
          kind = find_kind
          kind.update!(kind_params)
          render json: { gift_voucher_kind: serialize(kind) }
        end

        def destroy
          kind = find_kind
          return head(:no_content) if kind.destroy

          render_error("gift_voucher_kind_in_use", :conflict)
        end

        private

        def find_kind = Current.hub.gift_voucher_kinds.find(params[:id])

        # Le type d'activité se résout dans le hub : un id étranger est refusé (422).
        def kind_params
          permitted = params.permit(*GiftVoucherKind::EDITABLE_ATTRIBUTES)
          if permitted.key?(:training_type_id)
            permitted[:training_type_id] = Current.hub.training_types.find_by(id: permitted[:training_type_id])&.id
          end
          permitted
        end

        def serialize(kind) = AcademyGiftVouchersResource.kind(kind)
      end
    end
  end
end
