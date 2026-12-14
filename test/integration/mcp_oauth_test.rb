require "test_helper"

# LA CONNEXION D'UN CLIENT MCP PAR OAUTH 2.1 — le parcours que suit Claude quand
# on l'ajoute comme connecteur : découverte, enregistrement, consentement dans
# Terranova, échange du code (PKCE), puis appel de `/mcp` avec le jeton obtenu.
class McpOauthTest < ActionDispatch::IntegrationTest
  REDIRECT = "https://claude.ai/api/mcp/auth_callback".freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @verifier = SecureRandom.urlsafe_base64(48)
    @challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(@verifier), padding: false)
  end

  test "la découverte : ressource protégée et serveur d'autorisation" do
    get "/.well-known/oauth-protected-resource"
    assert_response :success
    resource = JSON.parse(response.body)
    assert_equal "http://www.example.com/mcp", resource["resource"]
    assert_equal [ "http://www.example.com" ], resource["authorization_servers"]

    get "/.well-known/oauth-protected-resource/mcp"
    assert_response :success

    get "/.well-known/oauth-authorization-server"
    meta = JSON.parse(response.body)
    assert_equal "http://www.example.com/oauth/token", meta["token_endpoint"]
    assert_equal [ "S256" ], meta["code_challenge_methods_supported"]
    assert_equal "http://www.example.com/oauth/register", meta["registration_endpoint"]
  end

  test "le parcours complet, jusqu'à un appel MCP au nom de la personne" do
    client_id = register

    # Pas connecté·e : la garde renvoie à la connexion, puis revient ici.
    get "/oauth/authorize", params: authorize_params(client_id)
    assert_redirected_to new_session_path

    sign_in_as @user
    get "/oauth/authorize", params: authorize_params(client_id)
    assert_response :success
    assert_select "[data-testid=oauth-consent]", 1
    assert_match "Claude", response.body

    post "/oauth/authorize", params: authorize_params(client_id).merge(decision: "allow", hub_id: @hub.id)
    location = URI.parse(response.location)
    assert_equal REDIRECT, "#{location.scheme}://#{location.host}#{location.path}"
    query = Rack::Utils.parse_query(location.query)
    assert_equal "xyz", query["state"]
    assert query["code"].present?

    assert_difference -> { @user.api_tokens.count }, 1 do
      post "/oauth/token", params: { grant_type: "authorization_code", code: query["code"], client_id: client_id,
                                     redirect_uri: REDIRECT, code_verifier: @verifier }
    end
    assert_response :success
    access_token = JSON.parse(response.body)["access_token"]
    token = @user.api_tokens.order(:id).last
    assert_equal @hub, token.hub
    assert_match "Claude", token.name, "le jeton se reconnaît dans Mon compte → Jetons API"

    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/call",
                           params: { name: "whoami", arguments: {} } }.to_json,
                 headers: { "Authorization" => "Bearer #{access_token}", "Content-Type" => "application/json" }
    assert_response :success
    assert_match @user.email_address, JSON.parse(response.body).dig("result", "content", 0, "text")

    # Le code ne sert qu'une fois.
    post "/oauth/token", params: { grant_type: "authorization_code", code: query["code"], client_id: client_id,
                                   redirect_uri: REDIRECT, code_verifier: @verifier }
    assert_response :bad_request
    assert_equal "invalid_grant", JSON.parse(response.body)["error"]
  end

  test "Mon compte → Jetons API dit où brancher Claude (écran React : la v1 y renvoie)" do
    sign_in_as @user
    get api_tokens_account_path
    assert_redirected_to "/app/account/api_tokens"
    # L'adresse du serveur MCP est affichée par l'écran React (CompteSecurite, bloc « Connecter Claude »).
  end

  test "un mauvais code_verifier ne délivre rien (PKCE)" do
    client_id = register
    code = authorize(client_id)
    assert_no_difference -> { ApiToken.count } do
      post "/oauth/token", params: { grant_type: "authorization_code", code: code, client_id: client_id,
                                     redirect_uri: REDIRECT, code_verifier: "pas-le-bon" }
    end
    assert_equal "invalid_grant", JSON.parse(response.body)["error"]
  end

  test "un code expiré ne délivre rien" do
    client_id = register
    code = authorize(client_id)
    travel OauthAuthorizationCode::TTL + 1.minute do
      post "/oauth/token", params: { grant_type: "authorization_code", code: code, client_id: client_id,
                                     redirect_uri: REDIRECT, code_verifier: @verifier }
    end
    assert_equal "invalid_grant", JSON.parse(response.body)["error"]
  end

  test "refuser renvoie access_denied au client, sans code" do
    client_id = register
    sign_in_as @user
    post "/oauth/authorize", params: authorize_params(client_id).merge(decision: "deny", hub_id: @hub.id)
    query = Rack::Utils.parse_query(URI.parse(response.location).query)
    assert_equal "access_denied", query["error"]
    assert_nil query["code"]
  end

  test "un client_id falsifié ou une adresse de retour étrangère s'affichent ici, sans redirection" do
    client_id = register
    sign_in_as @user

    get "/oauth/authorize", params: authorize_params("#{client_id}x")
    assert_response :bad_request
    assert_select "[data-testid=oauth-error]", 1

    get "/oauth/authorize", params: authorize_params(client_id).merge(redirect_uri: "https://evil.example/cb")
    assert_response :bad_request
  end

  test "un hub dont on n'est pas membre n'est pas accordé" do
    client_id = register
    @user = users(:two) # membre de Wallonie seulement
    sign_in_as @user
    autre_hub = hubs(:catalunya)
    assert_not @user.memberships.exists?(hub: autre_hub), "prémisse : pas membre de ce hub"
    assert_no_difference -> { OauthAuthorizationCode.count } do
      post "/oauth/authorize", params: authorize_params(client_id).merge(decision: "allow", hub_id: autre_hub.id)
    end
    assert_equal "access_denied", Rack::Utils.parse_query(URI.parse(response.location).query)["error"]
  end

  test "PKCE est obligatoire" do
    client_id = register
    sign_in_as @user
    get "/oauth/authorize", params: authorize_params(client_id).except(:code_challenge)
    assert_equal "invalid_request", Rack::Utils.parse_query(URI.parse(response.location).query)["error"]
  end

  test "l'enregistrement refuse une adresse de retour http hors bouclage" do
    post "/oauth/register", params: { client_name: "x", redirect_uris: [ "http://evil.example/cb" ] }.to_json,
                            headers: { "Content-Type" => "application/json" }
    assert_response :bad_request
    assert_equal "invalid_client_metadata", JSON.parse(response.body)["error"]
  end

  test "un client confidentiel doit présenter son secret" do
    post "/oauth/register", params: { client_name: "Claude", redirect_uris: [ REDIRECT ],
                                      token_endpoint_auth_method: "client_secret_post" }.to_json,
                            headers: { "Content-Type" => "application/json" }
    registered = JSON.parse(response.body)
    assert registered["client_secret"].present?
    code = authorize(registered["client_id"])

    post "/oauth/token", params: { grant_type: "authorization_code", code: code, client_id: registered["client_id"],
                                   redirect_uri: REDIRECT, code_verifier: @verifier, client_secret: "faux" }
    assert_response :unauthorized

    post "/oauth/token", params: { grant_type: "authorization_code", code: code, client_id: registered["client_id"],
                                   redirect_uri: REDIRECT, code_verifier: @verifier },
                         headers: { "Authorization" => ActionController::HttpAuthentication::Basic
                                     .encode_credentials(registered["client_id"], registered["client_secret"]) }
    assert_response :success
  end

  private

  def register
    post "/oauth/register", params: { client_name: "Claude", redirect_uris: [ REDIRECT ] }.to_json,
                            headers: { "Content-Type" => "application/json" }
    assert_response :created
    JSON.parse(response.body)["client_id"]
  end

  def authorize_params(client_id)
    { response_type: "code", client_id: client_id, redirect_uri: REDIRECT, state: "xyz",
      code_challenge: @challenge, code_challenge_method: "S256", scope: "terranova",
      resource: "http://www.example.com/mcp" }
  end

  def authorize(client_id)
    sign_in_as @user
    post "/oauth/authorize", params: authorize_params(client_id).merge(decision: "allow", hub_id: @hub.id)
    Rack::Utils.parse_query(URI.parse(response.location).query)["code"]
  end
end
