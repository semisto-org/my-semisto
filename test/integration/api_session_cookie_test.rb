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
    other = Hub.where.not(id: @moi.memberships.select(:hub_id)).first
    skip "aucun hub hors rattachement dans les fixtures" unless other
    sign_in_as @moi
    get "/api/v1/me", headers: { "X-Hub-Id" => other.id.to_s }
    assert_response :unprocessable_content
  end

  # ISC-239 — une écriture par cookie pendant une impersonation garde l'acteur réel.
  test "pendant une impersonation, une écriture par l'API est annotée du superadmin" do
    @moi.update!(superadmin: true)
    target = users(:two)
    sign_in_as @moi
    post switch_hub_path(@hub)
    project = Project.create!(hub: @hub, name: "Onboarding", kind: "circle", creator: @moi, access: "all_access")
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    imp = ImpersonationSession.order(:id).last
    assert_equal target, imp.target_user

    assert_difference -> { Recording.count }, 1 do
      post "/api/v1/recordings", params: { type: "Todoset", project_id: project.id, title: "Liste" },
           headers: { "X-Hub-Id" => @hub.id.to_s, "Origin" => origine }
    end
    assert_response :created
    event = Event.where(action: "created").order(:id).last
    assert_equal target, event.actor
    assert_equal imp, event.impersonation_session
    assert_equal @moi, event.real_actor
  end

  test "sans X-Hub-Id, l'API suit le hub choisi à l'écran" do
    other = hubs(:catalunya)
    sign_in_as @moi
    post switch_hub_path(other)
    get "/api/v1/me"
    assert_response :success
    assert_equal other.id, corps.dig("me", "current_hub", "id")

    post switch_hub_path(@hub)
    get "/api/v1/me"
    assert_equal @hub.id, corps.dig("me", "current_hub", "id")
  end
end
