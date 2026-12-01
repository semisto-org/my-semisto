module Api
  module V1
    module Administratio
      # Parité interface ↔ API (2026-10-05) — le BARÈME des cotisations du hub
      # (Epic #355, P2), comme l'écran Administratio › Barème : ajouter une période
      # tarifaire (typiquement future), en retirer une. La garde « une période
      # commencée ne se supprime pas » vit dans le MODÈLE (before_destroy) ; la
      # structure est validée dans le hub par le modèle (ISC-204). La lecture
      # existe déjà à `GET /asbl/rates`. Montant en CENTS (`amount_cents`), ou en
      # euros (`amount_euros`) comme le formulaire.
      class MembershipFeeRatesController < BaseController
        def create
          rate = current_hub.membership_fee_rates.create!(rate_params.merge(amount_cents: amount_cents))
          render json: { rate: serialize(rate) }, status: :created
        end

        def destroy
          rate = current_hub.membership_fee_rates.find(params[:id])
          return head :no_content if rate.destroy

          render_error("undeletable", :unprocessable_content, messages: rate.errors.full_messages)
        end

        private

        def rate_params
          params.permit(:membership_type, :valid_from, :valid_until, :structure_id)
        end

        def amount_cents
          return params[:amount_cents].to_i if params[:amount_cents].present?
          (params[:amount_euros].to_s.tr(",", ".").to_d * 100).to_i
        rescue ArgumentError
          0
        end

        def serialize(rate)
          { id: rate.id, membership_type: rate.membership_type, amount_cents: rate.amount_cents,
            valid_from: rate.valid_from, valid_until: rate.valid_until, structure_id: rate.structure_id }
        end
      end
    end
  end
end
