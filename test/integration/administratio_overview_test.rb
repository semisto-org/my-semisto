require "test_helper"

# Administratio (finances) inc. 4 — la vue d'ensemble : KPIs (recettes, dépenses,
# solde net, caisse) + encours. Agrégation pure (aucun nouveau modèle).
class AdministratioOverviewTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "la vue d'ensemble rend les KPIs" do
    get administratio_overview_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.overview.title")
    assert_select "[data-testid=overview-kpis]"
    assert_select "[data-testid=kpi-net]"
  end

  test "les KPIs agrègent recettes, dépenses et solde net de l'année" do
    @hub.revenues.create!(name: "Vente", amount_excl_vat_euros: "300", vat_rate: "0", status: "received", payment_method: "bank_transfer", date: Date.current)
    @hub.expenses.create!(name: "Achat", amount_excl_vat_euros: "100", vat_rate: "0", status: "paid", payment_type: "bank_transfer", invoice_date: Date.current)
    get administratio_overview_path
    assert_response :success
    # Solde net = 300 − 100 = 200 €
    assert_select "[data-testid=kpi-revenues]", text: /300/
    assert_select "[data-testid=kpi-expenses]", text: /100/
    assert_select "[data-testid=kpi-net]", text: /200/
  end

  test "le solde de caisse KPI reflète les mouvements cash" do
    @hub.revenues.create!(name: "Vente cash", amount_excl_vat_euros: "80", vat_rate: "0", status: "received", payment_method: "cash", date: Date.current)
    get administratio_overview_path
    assert_response :success
    assert_select "[data-testid=kpi-caisse]", text: /80/
  end

  test "isolation hub : aucune donnée d'un autre hub dans les KPIs" do
    hubs(:catalunya).revenues.create!(name: "SECRET", amount_excl_vat_euros: "9999", vat_rate: "0", status: "received", payment_method: "bank_transfer", date: Date.current)
    get administratio_overview_path
    assert_no_match "9 999", response.body
    assert_no_match "SECRET", response.body
  end
end
