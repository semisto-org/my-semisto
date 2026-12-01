module Oauth
  # POST /oauth/register — enregistrement dynamique d'un client (RFC 7591).
  class RegistrationsController < ActionController::API
    before_action { response.headers["Access-Control-Allow-Origin"] = "*" }

    def create
      metadata = request.request_parameters.presence || JSON.parse(request.raw_post.presence || "{}")
      client = Oauth::Client.register(metadata)

      body = {
        client_id: client.client_id,
        client_id_issued_at: Time.current.to_i,
        client_name: client.name,
        redirect_uris: client.redirect_uris,
        token_endpoint_auth_method: client.auth_method,
        grant_types: [ "authorization_code" ],
        response_types: [ "code" ],
        scope: Oauth::SCOPE
      }
      body.merge!(client_secret: client.secret, client_secret_expires_at: 0) if client.confidential?
      render json: body, status: :created
    rescue JSON::ParserError, Oauth::Client::InvalidMetadata => e
      field = e.is_a?(JSON::ParserError) ? "body" : e.message
      render json: { error: "invalid_client_metadata", error_description: "#{field} invalide" }, status: :bad_request
    end
  end
end
