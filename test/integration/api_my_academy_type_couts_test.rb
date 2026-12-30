require "test_helper"

# v2 : le modèle de coûts d'un type d'activité (`GET /api/v1/my/academy/types/:id/costs`),
# pour l'écran React `/app/academy/types/:id/costs`. Le calculateur de l'écran v1
# `/academio/types/:id/edit` : la même garde (le grant `academio` dans le hub
# courant), les mêmes chiffres (`PriceEstimate`), rien d'un autre hub. Il s'écrit
# par `PATCH /api/v1/academio/types/:type_id/cost_model`.
class ApiMyAcademyTypeCoutsTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  LIGNES = [
    { "kind" => "trainer", "label" => "Formateur·rice", "per" => "session", "quantity" => "2", "unit_euros" => "300" },
    { "kind" => "other", "label" => "Café", "per" => "participant", "quantity" => "1", "unit_euros" => "5" }
  ].freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def lire(type = @type)
    get "/api/v1/my/academy/types/#{type.id}/costs"
    assert_response :success
    JSON.parse(response.body).fetch("academy_type_couts")
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "sans modèle : un calcul vierge, annoncé comme tel, sans pot commun ni « repartir »" do
    c = lire
    assert_equal [ @type.id, "Taille" ], c["type"].values_at("id", "nom")
    assert_equal "blank", c.dig("calcul", "estimation", "source")
    assert_equal PriceEstimate::PRESETS.size, c.dig("calcul", "estimation", "lines").size, "les lignes proposées d'office, à zéro"
    assert_equal false, c.dig("calcul", "repartir")
    assert_nil c.dig("calcul", "taux_pot_commun")
    assert_nil c.dig("calcul", "source"), "pas de bandeau sur l'écran du type, comme la v1"
    assert_includes c.dig("calcul", "genres").keys, "trainer"
    assert_equal({ "catalogue" => "/app/academy/types", "fiche" => "/app/academy/types/#{@type.id}",
                   "activite" => "/app/academy/types/#{@type.id}/sessions" }, c["liens"])
  end

  test "avec un modèle enregistré par l'API : les entrées et les résultats reviennent" do
    patch "/api/v1/academio/types/#{@type.id}/cost_model", headers: ORIGINE, as: :json,
                                                          params: { participants: "10", margin_percent: "30", lines: LIGNES }
    assert_response :success

    e = lire.dig("calcul", "estimation")
    assert_equal "type", e["source"]
    assert_equal 10, e["participants"]
    assert_equal 2, e["lines"].size
    assert_equal 60_000, e["fixed_cents"]
    assert_equal 500, e["variable_cents"]
    assert e["price_incl_vat_cents"].positive?
    assert_nil lire.dig("calcul", "source")
  end

  test "sans le grant academio dans ce hub : 403" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/types/#{@type.id}/costs"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "un jeton sans le scope academio : 403 ; avec lui, 200" do
    get "/api/v1/my/academy/types/#{@type.id}/costs", headers: auth_for(@moi, %w[projecto])
    assert_response :forbidden
    get "/api/v1/my/academy/types/#{@type.id}/costs", headers: auth_for(@moi, %w[projecto academio])
    assert_response :success
  end

  test "isolation : un type d'un autre hub n'existe pas (404)" do
    elsewhere = hubs(:catalunya).training_types.create!(name: "Taille ailleurs", color: "#3B82F6")
    get "/api/v1/my/academy/types/#{elsewhere.id}/costs"
    assert_response :not_found
  end
end
