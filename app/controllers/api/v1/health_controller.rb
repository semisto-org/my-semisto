module Api
  module V1
    class HealthController < BaseController
      skip_before_action :authenticate_api_token!
      skip_before_action :set_api_hub

      # GET /api/v1/health — ISC-1. No auth required.
      # ISC-317 — `revision` = le SHA du build (SOURCE_COMMIT, posé par Coolify
      # au conteneur) : « version déployée == HEAD » se vérifie par un simple
      # curl, sans SSH. Absent (null) en local/test — le health ne ment pas.
      # `frontend` = the version of the deployed React app (`SpaController.build_version`),
      # which an open page compares with its own to offer « Recharger ».
      def show
        response.headers["Cache-Control"] = "no-store"
        render json: { status: "ok", service: "terranova", time: Time.current.iso8601,
                       revision: ENV["SOURCE_COMMIT"].presence,
                       frontend: SpaController.build_version }
      end
    end
  end
end
