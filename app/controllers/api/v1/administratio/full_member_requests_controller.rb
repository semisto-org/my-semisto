module Api
  module V1
    module Administratio
      # Parité interface ↔ API (2026-10-05) — décision sur les demandes « devenir
      # effectif » (Epic #355, P6), comme le bandeau de la liste Membres. Seule une
      # demande EN ATTENTE du hub courant se décide (sinon 404, comme à l'écran).
      # Accepter passe l'adhésion en effectif à `effective_on` (défaut : aujourd'hui
      # — à l'écran, la date de l'AG qui l'accepte), journalisé via change_type!.
      # La liste vit déjà à `GET /asbl/full_member_requests`.
      #
      # A17 : décider pour l'AG est réservé aux admins du hub (v1 et v2) ; la
      # date se lit en ISO (AAAA-MM-JJ) et rien d'autre.
      class FullMemberRequestsController < BaseController
        before_action :require_api_admin!
        before_action :set_request

        def accept
          effective_on = params[:effective_on].presence || Date.current.iso8601
          @request.accept!(effective_on: Date.iso8601(effective_on.to_s))
          render json: { full_member_request: serialize(@request) }
        rescue Date::Error
          render_error("invalid", :unprocessable_content, messages: [ "effective_on : date invalide (YYYY-MM-DD)" ])
        end

        def decline
          @request.decline!
          render json: { full_member_request: serialize(@request) }
        end

        private

        def set_request
          @request = current_hub.full_member_requests.pending.find(params[:id])
        end

        def serialize(request)
          { id: request.id, status: request.status, decided_on: request.decided_on,
            member_enrollment_id: request.member_enrollment_id }
        end
      end
    end
  end
end
