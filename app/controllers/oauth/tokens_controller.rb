module Oauth
  # POST /oauth/token — l'échange du code contre un jeton (RFC 6749 §4.1.3 + PKCE).
  #
  # Le jeton délivré est un `ApiToken` PERSONNEL ordinaire : il apparaît dans
  # Mon compte → Jetons API, s'y révoque, et ne donne jamais plus que son
  # porteur (les scopes portés sont intersectés à chaque requête avec ses
  # droits réels). Pas d'expiration ni de jeton de rafraîchissement, comme les
  # jetons créés à la main : la révocation est le geste de fin.
  class TokensController < ActionController::API
    # Tous les scopes d'interface, sauf `network` (pont superadmin inter-hubs,
    # émis ailleurs) et les scopes de service (`asbl:standing`, émis à la main
    # pour un seul client) : ce qui n'est pas accordé à la personne reste inerte.
    TOKEN_SCOPES = (ApiToken::SCOPES - %w[network] - ApiToken::SERVICE_SCOPES).freeze

    before_action do
      response.headers["Access-Control-Allow-Origin"] = "*"
      response.headers["Cache-Control"] = "no-store"
    end

    def create
      return oauth_error("unsupported_grant_type") unless params[:grant_type] == "authorization_code"

      client_id, client_secret = client_credentials
      client = Oauth::Client.find(client_id)
      return oauth_error("invalid_client", :unauthorized) unless client
      return oauth_error("invalid_client", :unauthorized) if client.confidential? && !client.secret_matches?(client_secret)

      code = OauthAuthorizationCode.find_by_raw(params[:code])
      return oauth_error("invalid_grant") unless code && valid_grant?(code, client)
      return oauth_error("invalid_grant") unless code.redeem!

      token = code.user.api_tokens.create!(
        hub: code.hub,
        name: I18n.t("oauth.token_name", client: code.client_name.presence || client.name),
        scopes: TOKEN_SCOPES
      )
      render json: { access_token: token.raw_token, token_type: "Bearer", scope: Oauth::SCOPE }
    end

    private

    def valid_grant?(code, client)
      !code.expired? && code.used_at.nil? &&
        code.client_id == client.client_id &&
        code.redirect_uri == params[:redirect_uri].to_s &&
        code.verifier_matches?(params[:code_verifier])
    end

    # `client_secret_basic` (en-tête) ou `client_secret_post` / client public (corps).
    def client_credentials
      if request.authorization.to_s.start_with?("Basic ")
        id, secret = Base64.decode64(request.authorization.to_s.delete_prefix("Basic ")).split(":", 2)
        [ CGI.unescape(id.to_s), CGI.unescape(secret.to_s) ]
      else
        [ params[:client_id], params[:client_secret] ]
      end
    end

    def oauth_error(code, status = :bad_request)
      render json: { error: code }, status: status
    end
  end
end
