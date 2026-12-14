require "test_helper"

# v2 : la mémoire des filtres des Dépenses et des Recettes (la session du
# navigateur, par hub et par liste, la clé de l'ancienne liste v1).
class ApiMyAdministratifFiltresTest < ActionDispatch::IntegrationTest
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  def chemin(liste) = "/api/v1/my/administratif/filtres/#{liste}"

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "sans le grant administratio : 403, en lecture comme en écriture" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get chemin("depenses")
    assert_response :forbidden
    put chemin("depenses"), params: { filtres: { q: "x" } }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
  end

  test "rien de retenu : des filtres vides" do
    get chemin("recettes")
    assert_response :success
    assert_equal({}, response.parsed_body["filtres"])
  end

  test "une liste inconnue : 404" do
    get chemin("mouvements")
    assert_response :not_found
    put chemin("mouvements"), params: { filtres: { q: "x" } }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
  end

  test "ce que l'écran retient se relit, par liste, sans valeur vide ni clé inconnue" do
    put chemin("depenses"), params: { filtres: { q: "terreau", status: "paid", pole_id: "", structure_id: "3", inconnue: "x" } }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal({ "q" => "terreau", "status" => "paid" }, response.parsed_body["filtres"])

    get chemin("depenses")
    assert_equal({ "q" => "terreau", "status" => "paid" }, response.parsed_body["filtres"])
    get chemin("recettes")
    assert_equal({}, response.parsed_body["filtres"])
  end

  test "une valeur trop longue est plafonnée : la session ne déborde pas" do
    put chemin("depenses"), params: { filtres: { q: "x" * 5_000 } }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal Administratio::MemoireFiltres::LONGUEUR_MAX, response.parsed_body.dig("filtres", "q").length
    get chemin("depenses")
    assert_equal Administratio::MemoireFiltres::LONGUEUR_MAX, response.parsed_body.dig("filtres", "q").length
  end

  test "retenir sans filtre oublie la liste" do
    put chemin("depenses"), params: { filtres: { q: "terreau" } }, as: :json, headers: MEME_ORIGINE
    put chemin("depenses"), params: { filtres: {} }, as: :json, headers: MEME_ORIGINE
    get chemin("depenses")
    assert_equal({}, response.parsed_body["filtres"])
  end

  test "la mémoire est celle du hub courant : un autre hub ne la voit pas" do
    put chemin("depenses"), params: { filtres: { q: "terreau" } }, as: :json, headers: MEME_ORIGINE
    autre = hubs(:catalunya)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: autre)
    post switch_hub_path(autre)
    get chemin("depenses")
    assert_equal({}, response.parsed_body["filtres"])
  end

  test "un navigateur d'un autre site ne retient rien (même origine exigée pour écrire)" do
    put chemin("depenses"), params: { filtres: { q: "x" } }, as: :json, headers: { "Origin" => "https://autre.exemple.org" }
    assert_response :forbidden
    get chemin("depenses")
    assert_equal({}, response.parsed_body["filtres"])
  end
end
