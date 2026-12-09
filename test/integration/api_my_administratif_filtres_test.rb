require "test_helper"

# v2 : la mémoire des filtres des Dépenses et des Recettes, PARTAGÉE avec la v1
# (même session, même clé) : ce qu'une liste v1 retient, l'API le rend, et ce
# que l'écran React retient, la liste v1 le remet.
class ApiMyAdministratifFiltresTest < ActionDispatch::IntegrationTest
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
    put chemin("depenses"), params: { filtres: { q: "x" } }, as: :json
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
    put chemin("mouvements"), params: { filtres: { q: "x" } }, as: :json
    assert_response :not_found
  end

  test "ce que l'écran retient se relit, par liste, sans valeur vide ni clé inconnue" do
    put chemin("depenses"), params: { filtres: { q: "terreau", status: "paid", pole_id: "", structure_id: "3", inconnue: "x" } }, as: :json
    assert_response :success
    assert_equal({ "q" => "terreau", "status" => "paid" }, response.parsed_body["filtres"])

    get chemin("depenses")
    assert_equal({ "q" => "terreau", "status" => "paid" }, response.parsed_body["filtres"])
    get chemin("recettes")
    assert_equal({}, response.parsed_body["filtres"])
  end

  test "retenir sans filtre oublie la liste" do
    put chemin("depenses"), params: { filtres: { q: "terreau" } }, as: :json
    put chemin("depenses"), params: { filtres: {} }, as: :json
    get chemin("depenses")
    assert_equal({}, response.parsed_body["filtres"])
  end

  test "la mémoire est celle du hub courant : un autre hub ne la voit pas" do
    put chemin("depenses"), params: { filtres: { q: "terreau" } }, as: :json
    autre = hubs(:catalunya)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: autre)
    post switch_hub_path(autre)
    get chemin("depenses")
    assert_equal({}, response.parsed_body["filtres"])
  end

  test "partagée avec la v1 : la liste v1 retient pour l'API, l'API retient pour la liste v1" do
    get administratio_expenses_path(status: "ready_for_payment", q: "terreau")
    get chemin("depenses")
    assert_equal({ "q" => "terreau", "status" => "ready_for_payment" }, response.parsed_body["filtres"])

    put chemin("recettes"), params: { filtres: { q: "Form" } }, as: :json
    get administratio_revenues_path
    assert_redirected_to administratio_revenues_path(q: "Form")
  end
end
