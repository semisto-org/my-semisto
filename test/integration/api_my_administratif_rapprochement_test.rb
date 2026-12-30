require "test_helper"

# v2 : l'écran Rapprochement d'Administratif. La coquille
# (`/api/v1/my/administration/reconciliation`) ; la file et les gestes passent par
# l'API du rapprochement et du grand livre, testées de leur côté.
class ApiMyAdministratifRapprochementTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/reconciliation".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "sans le grant administratio : 403" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
  end

  test "la coquille : l'exercice demandé, et la barre mène au Rapprochement v2" do
    get URL, params: { fiscal_year: "2026" }
    assert_response :success
    corps = response.parsed_body["administratif_rapprochement"]
    assert_equal 2026, corps.dig("contexte", "exercice")
    entree = corps.dig("barre", "groupes").flat_map { _1["entrees"] }.find { _1["cle"] == "reconciliation" }
    assert_match %r{\A/app/administration/reconciliation\?}, entree["url"]
  end
end
