require "application_system_test_case"

# Reproduction STRICTE du geste « corriger une cellule » (feedback Michael :
# « l'édition en mode Google Sheet n'est PAS fonctionnelle »). Aucune garde
# molle : chaque étape DOIT réussir, sinon le test échoue et révèle la casse.
class PlantoCellEditStrictTest < ApplicationSystemTestCase
  # La base est gelée (étape 8) : ces tests éprouvent son écriture.
  setup    { lever_le_gel_des_plantes! }
  teardown { regeler_les_plantes! }

  setup do
    @user = users(:one)
    InterfaceGrant.create!(user: @user, interface: "planto")
    genus = Plant::Genus.create!(latin_name: "Malus", common_name: "Pommier")
    @species = Plant::Species.create!(genus: genus, latin_name: "Malus domestica",
                                      common_names_fr: "Pommier commun", plant_type: "tree")
  end

  test "STRICT: click cell, edit, save via button, value persists" do
    sign_in_as @user
    visit planto_species_index_path

    # 1. La cellule est un lien d'édition (grant présent).
    assert_selector "a[data-testid=cell-common_names_fr]", wait: ATTENTE_SERVEUR
    find("a[data-testid=cell-common_names_fr]", match: :first).click

    # 2. Le formulaire inline apparaît DANS le frame de la cellule.
    assert_selector "input[name=value]", wait: ATTENTE_SERVEUR
    fill_in "value", with: "Pomme de table"

    # 3. Sauvegarde par le bouton ✓.
    find("[data-testid=cell-save]").click

    # 4. Retour en lecture avec la nouvelle valeur, sans rechargement.
    assert_selector "a[data-testid=cell-common_names_fr]", text: "Pomme de table", wait: ATTENTE_SERVEUR
    assert_equal "Pomme de table", @species.reload.common_names_fr
  end

  test "STRICT: Enter in a text cell saves too" do
    sign_in_as @user
    visit planto_species_index_path
    find("a[data-testid=cell-common_names_fr]", match: :first).click
    assert_selector "input[name=value]", wait: ATTENTE_SERVEUR
    fill_in "value", with: "Pomme du verger"
    find("input[name=value]").send_keys :enter
    assert_selector "a[data-testid=cell-common_names_fr]", text: "Pomme du verger", wait: ATTENTE_SERVEUR
    assert_equal "Pomme du verger", @species.reload.common_names_fr
  end

  test "STRICT: Escape cancels the edit without saving" do
    sign_in_as @user
    visit planto_species_index_path
    find("a[data-testid=cell-common_names_fr]", match: :first).click
    assert_selector "input[name=value]", wait: ATTENTE_SERVEUR
    fill_in "value", with: "Ne me sauve pas"
    find("input[name=value]").send_keys :escape
    assert_selector "a[data-testid=cell-common_names_fr]", text: "Pommier commun", wait: ATTENTE_SERVEUR
    assert_equal "Pommier commun", @species.reload.common_names_fr
  end

  test "STRICT: select cell (type) saves on change" do
    sign_in_as @user
    visit planto_species_index_path
    find("a[data-testid=cell-plant_type]", match: :first).click
    assert_selector "select[name=value]", wait: ATTENTE_SERVEUR
    select "Arbuste", from: "value"
    assert_selector "a[data-testid=cell-plant_type]", text: "Arbuste", wait: ATTENTE_SERVEUR
    assert_equal "shrub", @species.reload.plant_type
  end
end
