module Api
  module V1
    module Academio
      # Academy (2026-10-07) — les CODES PROMO des inscriptions, jumeaux de
      # `::Academio::PromoCodesController`. Même garde (grant `academio`), mêmes
      # champs (`PromoCode::EDITABLE_ATTRIBUTES`) ; `amount_euros` porte le montant
      # retiré (kind `amount`) ou le prix final (kind `price`). Un code déjà
      # utilisé ne se supprime pas (409 `promo_code_in_use`) : on le désactive.
      class PromoCodesController < BaseController
        def index
          codes = Current.hub.promo_codes.includes(:promo_code_activities).order(:code)
          render json: { promo_codes: codes.map { |c| serialize(c) } }
        end

        def create
          code = Current.hub.promo_codes.create!(promo_params)
          render json: { promo_code: serialize(code) }, status: :created
        end

        def update
          code = find_code
          code.update!(promo_params)
          render json: { promo_code: serialize(code) }
        end

        def destroy
          code = find_code
          return head(:no_content) if code.destroy

          render_error("promo_code_in_use", :conflict)
        end

        private

        def find_code = Current.hub.promo_codes.find(params[:id])

        # Les activités se résolvent dans le hub : un id étranger est ignoré.
        def promo_params
          permitted = params.permit(*PromoCode::EDITABLE_ATTRIBUTES)
          if permitted.key?(:activity_ids)
            permitted[:activity_ids] = Current.hub.projects.where(kind: "academy", is_template: false)
                                                .where(id: Array(permitted[:activity_ids]).compact_blank).pluck(:id)
          end
          permitted
        end

        def serialize(code)
          {
            id: code.id, code: code.code, label: code.label, discount_kind: code.discount_kind,
            percent_off: code.percent_off, amount_cents: code.amount_cents, summary: code.summary,
            starts_on: code.starts_on, ends_on: code.ends_on, max_uses: code.max_uses,
            uses_count: code.uses_count, active: code.active, state: code.state,
            activity_ids: code.promo_code_activities.map(&:project_id)
          }
        end
      end
    end
  end
end
