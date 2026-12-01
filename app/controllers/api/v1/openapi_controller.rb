module Api
  module V1
    class OpenapiController < BaseController
      skip_before_action :authenticate_api_token!
      skip_before_action :set_api_hub

      # GET /api/v1/openapi — live, generated spec (ISC-30).
      def show
        render json: OpenapiGenerator.call
      end
    end
  end
end
