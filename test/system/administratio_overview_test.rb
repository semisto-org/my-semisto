require "application_system_test_case"

# Administratio (finances) inc. 4 — vue d'ensemble. Rendu + capture PR.
class AdministratioOverviewTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @hub.revenues.create!(name: "Vente de plants — marché", amount_excl_vat_euros: "320", vat_rate: "0", category: "Ventes", status: "received", payment_method: "cash", date: Date.current)
    @hub.revenues.create!(name: "Subside Région wallonne", amount_excl_vat_euros: "5000", vat_rate: "exempt", category: "Subsides", status: "confirmed", payment_method: "bank_transfer", date: Date.current - 4)
    @hub.expenses.create!(name: "Honoraires comptable", supplier: "Fiduciaire Namur", amount_excl_vat_euros: "450", vat_rate: "21", category: "Administratif", status: "ready_for_payment", payment_type: "bank_transfer", invoice_date: Date.current - 5)
    @hub.expenses.create!(name: "Terreau bio", supplier: "Jardinerie", amount_excl_vat_euros: "240", vat_rate: "6", category: "Matériel", status: "paid", payment_type: "cash", invoice_date: Date.current - 2)
  end

  test "la vue d'ensemble rend les KPIs, l'encours et l'activité récente" do
    sign_in_as @user
    visit administratio_overview_path
    assert_selector "[data-testid=overview-kpis]"
    assert_selector "[data-testid=kpi-net]"
    assert_selector "[data-testid=administratio-tab-overview][aria-current=page]"
    assert_text "Vente de plants — marché"
    assert_text "Honoraires comptable"
    screenshot_responsive("administratio-vue-ensemble")
  end

  test "la racine d'Administratio atterrit sur la vue d'ensemble" do
    sign_in_as @user
    visit administratio_root_path
    assert_selector "[data-testid=overview-kpis]"
  end
end
