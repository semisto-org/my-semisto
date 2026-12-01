require "test_helper"

# ISC-222 (volet TVA) — page « Fiscalité » des Paramètres du hub : les admins
# éditent les taux de TVA du hub ; les formulaires de dépense proposent la config
# du hub courant (plus de liste belge en dur).
class HubSettingsFiscalityTest < ActionDispatch::IntegrationTest
  setup do
    @admin  = users(:one) # admin de Wallonie
    @member = users(:two) # membre de Wallonie
    @hub    = hubs(:wallonie)
  end

  def sign_in_admin
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  test "un admin voit la page Fiscalité avec les taux courants" do
    sign_in_admin
    get hub_settings_fiscality_path
    assert_response :success
    assert_select "[data-testid=fiscality-vat-rates][value=?]", "0, 6, 12, 21"
  end

  test "un membre non-admin est refusé" do
    sign_in_as @member
    post switch_hub_path(@hub)
    get hub_settings_fiscality_path
    assert_redirected_to root_path
  end

  test "mise à jour des taux vers un autre pays" do
    sign_in_admin
    patch hub_settings_fiscality_path, params: { hub: { vat_rates_text: "0, 5.5, 10, 20" } }
    assert_redirected_to hub_settings_fiscality_path
    assert_equal %w[0 5.5 10 20], @hub.reload.vat_rates
  end

  test "taux invalide → 422, la config ne change pas" do
    sign_in_admin
    patch hub_settings_fiscality_path, params: { hub: { vat_rates_text: "vingt-et-un" } }
    assert_response :unprocessable_entity
    assert_equal %w[0 6 12 21], @hub.reload.vat_rates
  end

  test "le formulaire de dépense propose les taux du hub, pas la liste belge" do
    InterfaceGrant.create!(user: @admin, interface: "administratio", hub: @hub)
    sign_in_admin
    patch hub_settings_fiscality_path, params: { hub: { vat_rates_text: "0, 4, 21" } }
    get new_administratio_expense_path
    assert_response :success
    assert_select "[data-testid=expense-vat] option[value='4']"
    assert_select "[data-testid=expense-vat] option[value='6']", count: 0
    assert_select "[data-testid=expense-vat] option[value='exempt']" # clé universelle toujours là
  end

  test "le dashboard des Paramètres du hub expose la carte Fiscalité" do
    sign_in_admin
    get hub_settings_root_path
    assert_select "[data-testid=hub-settings-fiscality-link]"
  end
end
