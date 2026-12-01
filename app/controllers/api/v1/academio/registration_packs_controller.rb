module Api
  module V1
    module Academio
      # Les packs d'une inscription : ce que le participant a acheté en lot.
      # Le prix par défaut vient du pack (before_validation du modèle).
      class RegistrationPacksController < BaseController
        def index
          scope = RegistrationPack.where(participant_id: hub_participants.select(:id))
          scope = scope.where(participant_id: params[:participant_id]) if params[:participant_id].present?
          render json: { registration_packs: scope.includes(:training_pack).map { |rp| serialize(rp) } }
        end

        def create
          participant = hub_participants.find(params.require(:participant_id))
          pack = RegistrationPack.create!(
            participant: participant,
            training_pack_id: params.require(:training_pack_id),
            quantity: params[:quantity].presence || 1,
            price_cents: params[:price_cents]
          )
          render json: { registration_pack: serialize(pack) }, status: :created
        end

        def destroy
          pack = RegistrationPack.where(participant_id: hub_participants.select(:id)).find(params[:id])
          pack.destroy!
          head :no_content
        end

        private

        def serialize(pack)
          {
            id: pack.id, participant_id: pack.participant_id,
            training_pack_id: pack.training_pack_id,
            pack: pack.training_pack&.name,
            quantity: pack.quantity, price_cents: pack.price_cents
          }
        end
      end
    end
  end
end
