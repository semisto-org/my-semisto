require "test_helper"

# Issue #372 — surface API des notes de frais kilométriques : LECTURE SEULE, derrière
# le scope `administratio`, hub-scopée (ISC-224/225). Même patron que les dépenses.
class ApiAdministratioMileageClaimsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub) # ISC-372
    @token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @claim = @hub.mileage_claims.create!(user: users(:two), kilometers: 120, period: "01-03/2026")
  end

  test "requires a valid token" do
    get "/api/v1/administratio/mileage_claims"
    assert_response :unauthorized
  end

  test "refuses a token without the administratio scope" do
    projecto = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/mileage_claims", headers: { "Authorization" => "Bearer #{projecto.raw_token}" }
    assert_response :forbidden
  end

  test "lists the mileage claims of the current hub with the derived amount" do
    get "/api/v1/administratio/mileage_claims", headers: @auth
    assert_response :success
    claims = JSON.parse(response.body)["mileage_claims"]
    assert_equal 1, claims.size
    assert_equal "KM-#{@claim.sequence_number}", claims.first["reference"]
    assert_equal 5_040, claims.first["amount_cents"]
    assert_equal "submitted", claims.first["status"]
  end

  test "filters by status" do
    get "/api/v1/administratio/mileage_claims", params: { status: "paid" }, headers: @auth
    assert_empty JSON.parse(response.body)["mileage_claims"]
  end

  test "shows a claim, and never one from another hub" do
    get "/api/v1/administratio/mileage_claims/#{@claim.id}", headers: @auth
    assert_response :success

    foreign = @other_hub.mileage_claims.create!(user: @user, kilometers: 10, period: "2026")
    get "/api/v1/administratio/mileage_claims/#{foreign.id}", headers: @auth
    assert_response :not_found
  end

  test "the OpenAPI spec advertises the mileage claims endpoints" do
    get "/api/v1/openapi.json", headers: @auth
    assert_response :success
    paths = JSON.parse(response.body)["paths"]
    assert paths.key?("/administratio/mileage_claims")
    assert paths.key?("/administratio/mileage_claims/{id}")
  end
end
