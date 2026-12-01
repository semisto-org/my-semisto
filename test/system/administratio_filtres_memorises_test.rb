require "application_system_test_case"

# 2026-10-22 (Michael) — les filtres des Recettes tiennent quand on part sur un
# autre écran par la barre puis qu'on revient ; « Effacer les filtres » les oublie.
class AdministratioFiltresMemorisesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    @hub.revenues.create!(name: "Formation taille fruitière", amount_excl_vat_euros: "450", vat_rate: "0", status: "confirmed",
                          payment_method: "bank_transfer", date: Date.current, pole: @academy)
    @hub.revenues.create!(name: "Vente de plants — marché", amount_excl_vat_euros: "320", vat_rate: "0", status: "received",
                          payment_method: "cash", date: Date.current)
    @hub.revenues.create!(name: "Subside Région wallonne", amount_excl_vat_euros: "5000", vat_rate: "exempt", status: "confirmed",
                          payment_method: "bank_transfer", date: Date.current - 4)
  end

  test "les filtres des Recettes sont retrouvés après un détour par les Dépenses" do
    sign_in_as @user
    visit administratio_revenues_path(pole_id: @academy.id)
    assert_selector "[data-testid=revenue-row]", count: 1

    js_click "[data-testid=administratio-tab-expenses]"
    assert_selector "[data-testid=administratio-tab-expenses][aria-current=page]"
    js_click "[data-testid=administratio-tab-revenues]"

    assert_selector "[data-testid=administratio-tab-revenues][aria-current=page]"
    assert_selector "[data-testid=revenue-row]", count: 1
    assert_text "Formation taille fruitière"
    assert_selector "select#pole_id option[selected][value='#{@academy.id}']", visible: :all
    assert_selector "[data-testid=finance-filters-reset]"
    capture("1-recettes-filtres-retrouves")

    js_click "[data-testid=finance-filters-reset]"
    assert_selector "[data-testid=revenue-row]", count: 3
    js_click "[data-testid=administratio-tab-expenses]"
    assert_selector "[data-testid=administratio-tab-expenses][aria-current=page]"
    js_click "[data-testid=administratio-tab-revenues]"
    assert_selector "[data-testid=administratio-tab-revenues][aria-current=page]"
    assert_selector "[data-testid=revenue-row]", count: 3
    capture("2-recettes-filtres-effaces")
  end

  private

  def capture(nom)
    dir = ENV["TN_CAPTURES"].presence || Rails.root.join("tmp", "screenshots", "filtres-conserves").to_s
    FileUtils.mkdir_p(dir)
    page.save_screenshot(File.join(dir, "#{nom}-desktop.png"))
  end
end
