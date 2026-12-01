module Oauth
  # Les deux documents de découverte qu'un client MCP lit avant de se connecter :
  # la ressource protégée (RFC 9728) dit QUI délivre les jetons pour `/mcp`, le
  # serveur d'autorisation (RFC 8414) dit OÙ s'enregistrer, consentir, échanger.
  # Terranova joue les deux rôles.
  class MetadataController < ActionController::API
    before_action { response.headers["Access-Control-Allow-Origin"] = "*" }

    def protected_resource
      render json: {
        resource: "#{request.base_url}/mcp",
        authorization_servers: [ request.base_url ],
        scopes_supported: [ Oauth::SCOPE ],
        bearer_methods_supported: [ "header" ],
        resource_name: I18n.t("app.name")
      }
    end

    def authorization_server
      base = request.base_url
      render json: {
        issuer: base,
        authorization_endpoint: "#{base}/oauth/authorize",
        token_endpoint: "#{base}/oauth/token",
        registration_endpoint: "#{base}/oauth/register",
        scopes_supported: [ Oauth::SCOPE ],
        response_types_supported: [ "code" ],
        response_modes_supported: [ "query" ],
        grant_types_supported: [ "authorization_code" ],
        code_challenge_methods_supported: [ "S256" ],
        token_endpoint_auth_methods_supported: [ "none", *Oauth::Client::SECRET_METHODS ],
        authorization_response_iss_parameter_supported: true
      }
    end
  end
end
