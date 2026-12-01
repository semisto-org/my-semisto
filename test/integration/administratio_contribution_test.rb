require "test_helper"

# #388 — la contribution au fonctionnement, de la saisie à la Vue d'ensemble.
class AdministratioContributionTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    InterfaceGrant.find_or_create_by!(user: users(:one), interface: "administratio", hub: @hub)
  end

  test "saisir une contribution depuis le formulaire de recette" do
    assert_difference -> { @hub.revenues.count }, 1 do
      post administratio_revenues_path, params: { revenue: {
        name: "Formation jardin-forêt", amount_excl_vat_euros: "100", vat_rate: "6",
        status: "received", contribution_euros: "12,50"
      } }
    end
    revenue = @hub.revenues.order(:id).last
    assert_equal 1_250, revenue.contribution_cents

    get administratio_revenues_path
    assert_response :success
    assert_select "[data-testid=revenue-contribution-cell]", /12,50/
  end

  test "une contribution supérieure au TTC est refusée avec un message" do
    assert_no_difference -> { @hub.revenues.count } do
      post administratio_revenues_path, params: { revenue: {
        name: "Trop généreuse", amount_excl_vat_euros: "100", vat_rate: "6",
        status: "received", contribution_euros: "500"
      } }
    end
    assert_response :unprocessable_entity
    assert_match "dépasser le TTC", response.body
  end

  test "la vue d'ensemble affiche le total des contributions de l'année" do
    @hub.revenues.create!(name: "A", amount_excl_vat_euros: "100", vat_rate: "6",
                          status: "received", date: Date.current, contribution_euros: "10")
    @hub.revenues.create!(name: "B", amount_excl_vat_euros: "100", vat_rate: "6",
                          status: "received", date: Date.current, contribution_euros: "25,50")
    # Hors année en cours : ne doit pas compter.
    @hub.revenues.create!(name: "Vieille", amount_excl_vat_euros: "100", vat_rate: "6",
                          status: "received", date: Date.current - 2.years, contribution_euros: "99")

    get administratio_overview_path
    assert_response :success
    assert_select "[data-testid=overview-contributions]", /35,50/
  end

  test "sans contribution, la vue d'ensemble n'affiche pas la ligne" do
    @hub.revenues.create!(name: "Sans contribution", amount_excl_vat_euros: "100",
                          vat_rate: "6", status: "received", date: Date.current)
    get administratio_overview_path
    assert_response :success
    assert_select "[data-testid=overview-contributions]", count: 0
  end
end
