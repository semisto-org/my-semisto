require "test_helper"

# #388 : la contribution au fonctionnement, de la saisie à la liste des recettes.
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
end
