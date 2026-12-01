require "test_helper"

# ISC-1509 / ISC-1510 / ISC-1511 / ISC-1512 — le socle de la lentille Finances :
# on y entre par un droit par hub (admin compris), tout y est en lecture sauf
# la dépense prévue, la structure se choisit par l'URL et une structure vide le
# dit, la fraîcheur des relevés passe avant tout chiffre.
class FinancioAccessTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)   # admin du hub
    @member = users(:two)  # simple membre
  end

  def enter_as(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  test "sans le droit financio, un membre est refusé" do
    enter_as @member
    get financio_root_path
    assert_response :redirect
  end

  test "sans le droit financio, un admin est refusé aussi (droit explicite pour tous)" do
    enter_as @admin
    get financio_root_path
    assert_response :redirect
  end

  test "avec le droit, un simple membre entre" do
    InterfaceGrant.create!(user: @member, interface: "financio", hub: @hub)
    enter_as @member
    get financio_root_path
    assert_response :success
    assert_select "h1", text: I18n.t("financio.home.show.title")
    assert_select "[data-testid=financio-nav]"
  end

  test "la lentille apparaît dans le sélecteur de celui qui a le droit, et seulement lui" do
    InterfaceGrant.create!(user: @member, interface: "financio", hub: @hub)
    Current.hub = @hub # le droit est PAR HUB : hors requête, on pose le hub courant
    assert_includes Interface.accessible_for(@member), "financio"
    assert_not_includes Interface.accessible_for(@admin), "financio"
    assert_equal "Finances", I18n.t("interface.financio")
  end

  test "l'admin peut attribuer le droit depuis Personnes" do
    assert_includes HubSettings::PeopleController::MANAGEABLE_INTERFACES, "financio"
    assert InterfaceGrant.new(user: @member, interface: "financio", hub: @hub).valid?
  end

  test "une structure sans aucune pièce le dit, sans afficher de zéros" do
    InterfaceGrant.create!(user: @member, interface: "financio", hub: @hub)
    ygg = structures(:yggdrasil)
    enter_as @member
    get financio_root_path(structure_id: ygg.id)
    assert_response :success
    assert_select "[data-testid=financio-empty-structure]"
    assert_select "[data-testid=kpi-available]", count: 0
  end

  test "la fraîcheur : discrète quand les relevés sont récents, en bannière au-delà de 14 jours" do
    InterfaceGrant.create!(user: @member, interface: "financio", hub: @hub)
    account = @hub.cash_accounts.create!(name: "Triodos", kind: "bank", iban: "BE00 0000 0000 0000", structure: Structure.default_for(@hub))
    account.transactions.create!(date: Date.current - 3, amount_cents: 10_000, counterpart: "Client")
    enter_as @member
    get financio_root_path
    assert_select "[data-testid=financio-fresh]"
    assert_select "[data-testid=financio-stale]", count: 0

    account.transactions.update_all(date: Date.current - 65)
    get financio_root_path
    assert_select "[data-testid=financio-stale]", text: /#{I18n.l(Date.current - 65, format: :long)}/
  end
end
