require "test_helper"

# v2 — l'app React appelle /api/v1 avec le cookie de session de l'écran.
#
# Ce que ce banc gèle :
# - le cookie authentifie la lecture comme un jeton ;
# - une écriture portée par le cookie n'est acceptée que depuis la même origine
#   (garde CSRF de l'API) ;
# - la session ne donne jamais plus que l'écran : les scopes d'interface sont
#   intersectés avec les droits réels, les scopes de service ne sont jamais portés ;
# - un en-tête Bearer présent mais faux n'est PAS rattrapé par le cookie.
class ApiSessionCookieTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
  end

  def corps = JSON.parse(response.body)
  def origine = "http://www.example.com"

  test "le cookie de session ouvre la lecture de l'API" do
    sign_in_as @moi
    get "/api/v1/me", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_equal @moi.id, corps.dig("me", "id")
  end

  test "sans cookie ni jeton, l'API refuse" do
    get "/api/v1/me"
    assert_response :unauthorized
    assert_equal "unauthorized", corps.dig("error", "code") || corps["error"]
  end

  test "un jeton Bearer faux n'est pas rattrapé par le cookie" do
    sign_in_as @moi
    get "/api/v1/me", headers: { "Authorization" => "Bearer faux" }
    assert_response :unauthorized
  end

  test "une écriture par cookie sans en-tête Origin est refusée" do
    sign_in_as @moi
    post "/api/v1/recordings", params: {}, as: :json
    assert_response :forbidden
    assert_includes response.body, "cross_origin"
  end

  test "une écriture par cookie depuis une autre origine est refusée" do
    sign_in_as @moi
    post "/api/v1/recordings", params: {}, as: :json, headers: { "Origin" => "https://pirate.example" }
    assert_response :forbidden
    assert_includes response.body, "cross_origin"
  end

  test "une écriture par cookie depuis la même origine passe la porte d'authentification" do
    sign_in_as @moi
    post "/api/v1/recordings", params: {}, as: :json, headers: { "Origin" => origine }
    assert_not_includes response.body, "cross_origin"
    assert_not_equal 401, response.status
  end

  test "la session ne porte jamais de scope de service" do
    sign_in_as @moi
    get "/api/v1/me", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_not_includes response.body, ApiToken::ASBL_STANDING
  end

  test "sans grant administratio, la session ne lit pas la compta" do
    InterfaceGrant.where(user: @moi).delete_all
    sign_in_as @moi
    get "/api/v1/administratio/journal", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_includes response.body, "insufficient_scope"
  end

  test "avec le grant administratio, la session lit la compta" do
    InterfaceGrant.find_or_create_by!(user: @moi, interface: "administratio", hub: @hub)
    sign_in_as @moi
    get "/api/v1/administratio/journal", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
  end

  test "un hub dont on n'est pas membre est refusé" do
    autre = Hub.where.not(id: @moi.memberships.select(:hub_id)).first
    skip "aucun hub hors rattachement dans les fixtures" unless autre
    sign_in_as @moi
    get "/api/v1/me", headers: { "X-Hub-Id" => autre.id.to_s }
    assert_response :unprocessable_content
  end
end
