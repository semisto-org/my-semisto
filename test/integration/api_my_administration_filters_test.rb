require "test_helper"

# v2 : la mémoire des filtres des Dépenses et des Recettes (la session du
# navigateur, par hub et par liste, la clé de l'ancienne liste v1).
class ApiMyAdministrationFiltersTest < ActionDispatch::IntegrationTest
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  def path(list) = "/api/v1/my/administration/filters/#{list}"

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "sans le grant administratio : 403, en lecture comme en écriture" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get path("expenses")
    assert_response :forbidden
    put path("expenses"), params: { filters: { q: "x" } }, as: :json, headers: SAME_ORIGIN
    assert_response :forbidden
  end

  test "rien de retenu : des filtres vides" do
    get path("revenues")
    assert_response :success
    assert_equal({}, response.parsed_body["filters"])
  end

  test "une liste inconnue : 404" do
    get path("mouvements")
    assert_response :not_found
    put path("mouvements"), params: { filters: { q: "x" } }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
  end

  test "ce que l'écran retient se relit, par liste, sans valeur vide ni clé inconnue" do
    put path("expenses"), params: { filters: { q: "terreau", status: "paid", pole_id: "", structure_id: "3", inconnue: "x" } }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_equal({ "q" => "terreau", "status" => "paid" }, response.parsed_body["filters"])

    get path("expenses")
    assert_equal({ "q" => "terreau", "status" => "paid" }, response.parsed_body["filters"])
    get path("revenues")
    assert_equal({}, response.parsed_body["filters"])
  end

  test "une valeur trop longue est plafonnée : la session ne déborde pas" do
    put path("expenses"), params: { filters: { q: "x" * 5_000 } }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_equal Administratio::FilterMemory::MAX_LENGTH, response.parsed_body.dig("filters", "q").length
    get path("expenses")
    assert_equal Administratio::FilterMemory::MAX_LENGTH, response.parsed_body.dig("filters", "q").length
  end

  test "retenir sans filtre oublie la liste" do
    put path("expenses"), params: { filters: { q: "terreau" } }, as: :json, headers: SAME_ORIGIN
    put path("expenses"), params: { filters: {} }, as: :json, headers: SAME_ORIGIN
    get path("expenses")
    assert_equal({}, response.parsed_body["filters"])
  end

  test "la mémoire est celle du hub courant : un autre hub ne la voit pas" do
    put path("expenses"), params: { filters: { q: "terreau" } }, as: :json, headers: SAME_ORIGIN
    other = hubs(:catalunya)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: other)
    post switch_hub_path(other)
    get path("expenses")
    assert_equal({}, response.parsed_body["filters"])
  end

  test "un navigateur d'un autre site ne retient rien (même origine exigée pour écrire)" do
    put path("expenses"), params: { filters: { q: "x" } }, as: :json, headers: { "Origin" => "https://autre.exemple.org" }
    assert_response :forbidden
    get path("expenses")
    assert_equal({}, response.parsed_body["filters"])
  end
end
