require "application_system_test_case"

# #387 — parcours complet : on ajoute une catégorie dans les Réglages du hub, puis
# elle est proposée à la saisie dans le formulaire de dépense.
class HubSettingsFinanceCategoriesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "administratio", hub: @hub)
  end

  test "ajouter une catégorie dans les réglages la propose ensuite dans le formulaire de dépense" do
    sign_in_as @user
    visit hub_settings_finance_categories_path
    # Le name finance_category[label] existe AUSSI sur chaque row d'edition —
    # cibler le champ d'AJOUT par son testid (#696).
    find("[data-testid=new-finance-category-label]").set("Semences et plants")
    js_submit "[data-testid=add-finance-category]"
    # Les rows sont des formulaires d edition inline : le label est la VALUE
    # d un input, pas du texte (#696, tri « perime »).
    assert_selector "[data-testid=finance-category-row] input[value=\"Semences et plants\"]", wait: ATTENTE_SERVEUR
    screenshot_responsive("hub-settings-categories-finances")

    visit new_administratio_expense_path
    assert_selector "[data-testid=expense-category-options] option[value='Semences et plants']", visible: :all
    screenshot_responsive("administratio-depense-categorie-referentiel")
  end
end
