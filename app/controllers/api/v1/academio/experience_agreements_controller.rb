module Api
  module V1
    module Academio
      # Semisto Experience (2026-10-07) — LA CONVENTION versionnée. Publier un
      # texte crée une nouvelle version ; la plus haute est en vigueur.
      class ExperienceAgreementsController < BaseController
        def index
          versions = Current.hub.experience_agreements.order(version: :desc)
          render json: { experience_agreements: versions.map { |a| serialize(a) } }
        end

        def create
          agreement = Current.hub.experience_agreements.create!(body: params.require(:body), published_by: Current.user)
          render json: { experience_agreement: serialize(agreement) }, status: :created
        end

        private

        def serialize(agreement)
          { id: agreement.id, version: agreement.version, body: RichHtml.sanitized_html(agreement.body),
            published_by_id: agreement.published_by_id, created_at: agreement.created_at }
        end
      end
    end
  end
end
