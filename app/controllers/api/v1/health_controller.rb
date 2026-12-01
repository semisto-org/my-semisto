module Api
  module V1
    class HealthController < BaseController
      skip_before_action :authenticate_api_token!
      skip_before_action :set_api_hub

      # GET /api/v1/health — ISC-1. No auth required.
      # ISC-317 — `revision` = le SHA du build (SOURCE_COMMIT, posé par Coolify
      # au conteneur) : « version déployée == HEAD » se vérifie par un simple
      # curl, sans SSH. Absent (null) en local/test — le health ne ment pas.
      def show
        render json: { status: "ok", service: "terranova", time: Time.current.iso8601,
                       revision: ENV["SOURCE_COMMIT"].presence }
      end
    end
  end
end
