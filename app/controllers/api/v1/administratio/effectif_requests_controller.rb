module Api
  module V1
    module Administratio
      # Parité interface ↔ API (2026-10-05) — décision sur les demandes « devenir
      # effectif » (Epic #355, P6), comme le bandeau de la liste Membres. Seule une
      # demande EN ATTENTE du hub courant se décide (sinon 404, comme à l'écran).
      # Accepter passe l'adhésion en effectif à `effective_on` (défaut : aujourd'hui
      # — à l'écran, la date de l'AG qui l'accepte), journalisé via change_type!.
      # La liste vit déjà à `GET /asbl/full_member_requests`.
      class EffectifRequestsController < BaseController
        before_action :set_request

        def accept
          effective_on = params[:effective_on].presence || Date.current.to_s
          @request.accept!(effective_on: Date.parse(effective_on))
          render json: { effectif_request: serialize(@request) }
        rescue Date::Error
          render_error("invalid", :unprocessable_content, messages: [ "effective_on : date invalide (YYYY-MM-DD)" ])
        end

        def decline
          @request.decline!
          render json: { effectif_request: serialize(@request) }
        end

        private

        def set_request
          @request = current_hub.effectif_requests.pending.find(params[:id])
        end

        def serialize(request)
          { id: request.id, status: request.status, decided_on: request.decided_on,
            member_enrollment_id: request.member_enrollment_id }
        end
      end
    end
  end
end
