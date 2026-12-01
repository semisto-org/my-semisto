require "application_system_test_case"

# Phase 7 — captures des écrans d'AJOUT + du geste « ajouter un nom vernaculaire »
# sur la fiche (Turbo Stream). Vérifie que les formulaires sont au niveau
# Basecamp (labels, espace, un bouton primaire) et fonctionnent de bout en bout.
class PlantoFormsTest < ApplicationSystemTestCase
  # La base est gelée (étape 8) : ces tests éprouvent son écriture.
  setup    { lever_le_gel_des_plantes! }
  teardown { regeler_les_plantes! }

  setup do
    @user = users(:one)
    InterfaceGrant.create!(user: @user, interface: "planto")
    @genus = Plant::Genus.create!(latin_name: "Malus", common_name: "Pommier")
    @species = Plant::Species.create!(genus: @genus, latin_name: "Malus domestica",
                                      common_names_fr: "Pommier commun", plant_type: "tree", edible_rating: 4)
  end

  test "the new species form is clean and creates a species end to end" do
    sign_in_as @user
    visit planto_species_index_path
    assert_selector "[data-testid=planto-add]"

    click_link I18n.t("planto.form.add_species")
    assert_selector "h1", text: I18n.t("planto.form.new_species_title")
    screenshot_responsive("planto-nouvelle-espece")

    fill_in "species[latin_name]", with: "Corylus avellana"
    select "Arbuste", from: "species[plant_type]"
    fill_in "species[common_names_fr]", with: "Noisetier commun"
    click_button I18n.t("planto.form.create_species")

    # On atterrit sur la fiche de l'espèce créée (page riche → laisser respirer).
    assert_selector "h1", text: "Corylus avellana", wait: 10
    assert Plant::Species.exists?(latin_name: "Corylus avellana")
  end

  test "adding a common name on the fiche updates in place (Turbo Stream)" do
    sign_in_as @user
    visit planto_species_path(@species)

    within "[data-testid=add-common-name]" do
      fill_in "common_name[name]", with: "Apple"
      select "Anglais", from: "common_name[language]"
      click_button I18n.t("planto.form.add_name")
    end

    assert_text "Apple", wait: ATTENTE_SERVEUR
    assert @species.common_names.exists?(name: "Apple")
    screenshot_responsive("planto-fiche-ajout-nom")
  end
end
