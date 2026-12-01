require "application_system_test_case"

# Administratio — gestion des structures + rattachement des pièces + TVA par structure.
class AdministratioStructuresTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    # Le hub de test (Catalunya) n'a qu'une structure par défaut : en ajouter une 2e.
    @franchise = @hub.structures.create!(name: "Pépinière ASBL", vat_regime: "franchise", position: 1)
  end

  test "gérer les structures : liste, badges, ajout" do
    sign_in_as @user
    visit administratio_structures_path
    assert_selector "[data-testid=administratio-tab-structures][aria-current=page]"
    assert_selector "[data-testid=structure-item]", count: 2
    assert_text I18n.t("administratio.structures.default_badge")
    assert_text I18n.t("administratio.structures.regime.franchise")

    within "[data-testid=structure-new-form]" do
      js_fill "structure[name]", "SRL Nouvelle"
      find("input[type=submit]").click
    end
    assert_selector "[data-testid=structure-item]", count: 3
    assert_text "SRL Nouvelle"
  end

  test "le formulaire de dépense propose la structure (défaut pré-sélectionné)" do
    sign_in_as @user
    visit new_administratio_expense_path
    select_el = find("[data-testid=finance-structure]")
    default = Structure.default_for(@hub)
    assert_equal default.id.to_s, select_el.value
    js_fill "expense[name]", "Terreau pépinière"
    js_fill "expense[amount_euros]", "50"
    select_el.select "Pépinière ASBL"
    js_submit "[data-testid=expense-submit]"
    assert_text "Terreau pépinière"
    assert_equal @franchise, @hub.expenses.find_by(name: "Terreau pépinière").structure
  end

  test "le dashboard TVA d'une structure en franchise masque les grilles" do
    sign_in_as @user
    visit administratio_tva_path(structure_id: @franchise.id)
    assert_selector "[data-testid=tva-franchise]"
    assert_no_selector "[data-testid=tva-grids-out]"
    assert_no_selector "[data-testid=tva-callout]"
    screenshot_responsive("administratio-structures-tva-franchise")
  end
end
