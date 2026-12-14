require "test_helper"

# #387 — référentiel géré des catégories de finances : CRUD dans les Réglages du
# hub, puis alimentation de la datalist des formulaires dépense/recette.
class HubSettingsFinanceCategoriesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    sign_in_as users(:one) # admin de Wallonie
    post switch_hub_path(@hub)
    InterfaceGrant.find_or_create_by!(user: users(:one), interface: "administratio", hub: @hub)
  end

  test "ajouter, renommer et désactiver une catégorie" do
    assert_difference -> { @hub.finance_categories.count }, 1 do
      post hub_settings_finance_categories_path, params: { finance_category: { label: "Matériel", kind: "expense" } }
    end
    category = @hub.finance_categories.find_by(label: "Matériel")
    assert_equal "expense", category.kind
    assert category.enabled?

    patch hub_settings_finance_category_path(category), params: { finance_category: { label: "Matériel & outillage" } }
    assert_equal "Matériel & outillage", category.reload.label

    patch hub_settings_finance_category_path(category), params: { finance_category: { enabled: false } }
    assert_not category.reload.enabled?

    get hub_settings_finance_categories_path(ancienne: 1)
    assert_response :success
    assert_match "Matériel &amp; outillage", response.body
  end

  test "un doublon est refusé sans planter la page" do
    post hub_settings_finance_categories_path, params: { finance_category: { label: "Loyer" } }
    assert_no_difference -> { @hub.finance_categories.count } do
      post hub_settings_finance_categories_path, params: { finance_category: { label: "loyer" } }
    end
    assert_redirected_to hub_settings_finance_categories_path
  end

  test "une catégorie hors référentiel reste acceptée à la saisie" do
    assert_difference -> { @hub.expenses.count }, 1 do
      post administratio_expenses_path, params: { expense: {
        name: "Achat imprévu", amount_excl_vat_euros: "42", vat_rate: "21",
        status: "paid", category: "Catégorie inventée"
      } }
    end
    assert_equal "Catégorie inventée", @hub.expenses.order(:id).last.category
    assert_empty @hub.finance_categories.where(label: "Catégorie inventée")
  end
end
