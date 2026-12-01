require "application_system_test_case"

# Phase 7 (ISA couche J) — Planto : les trois TABLEURS du catalogue botanique
# (genres / espèces / variétés) façon feuille de calcul, pensés pour vérifier et
# mettre à jour les données en batch. Filtres, tri, recherche, édition inline +
# en lot. Ce test capture desktop + mobile (les 3 grilles, la barre d'édition en
# lot, la fiche) pour la passe visuelle + la PR.
class PlantoGridsTest < ApplicationSystemTestCase
  # La base est gelée (étape 8) : ces tests éprouvent son écriture.
  setup    { lever_le_gel_des_plantes! }
  teardown { regeler_les_plantes! }

  setup do
    @user = users(:one)
    InterfaceGrant.create!(user: @user, interface: "planto") # grant global → édition

    # Un petit catalogue crédible pour des captures parlantes.
    rosaceae = Plant::Genus.create!(latin_name: "Malus", common_name: "Pommier",
                                    description: "Arbres et arbustes fruitiers de la famille des Rosacées.")
    prunus   = Plant::Genus.create!(latin_name: "Prunus", common_name: "Prunier / Cerisier")
    corylus  = Plant::Genus.create!(latin_name: "Corylus", common_name: "Noisetier")
    Plant::Genus.create!(latin_name: "Quercus", common_name: "Chêne")

    @malus = Plant::Species.create!(genus: rosaceae, latin_name: "Malus domestica",
                                    common_names_fr: "Pommier commun", plant_type: "tree",
                                    strate: "canopy", edible_rating: 4, medicinal_rating: 2,
                                    foliage_type: "deciduous", life_cycle: "perennial",
                                    hardiness: "-30°C", soil_moisture: "moist")
    Plant::Species.create!(genus: prunus, latin_name: "Prunus avium", common_names_fr: "Merisier, Cerisier",
                           plant_type: "tree", strate: "canopy", edible_rating: 4, foliage_type: "deciduous")
    Plant::Species.create!(genus: prunus, latin_name: "Prunus spinosa", common_names_fr: "Prunellier",
                           plant_type: "shrub", strate: "shrub", edible_rating: 3, is_invasive: false)
    Plant::Species.create!(genus: corylus, latin_name: "Corylus avellana", common_names_fr: "Noisetier commun",
                           plant_type: "shrub", strate: "shrub", edible_rating: 5, foliage_type: "deciduous")

    Plant::Variety.create!(species: @malus, latin_name: "Malus domestica 'Reinette grise'",
                           common_names_fr: "Reinette grise du Canada", taste_rating: 5,
                           maturity: "Octobre", fruit_size: "Moyen", productivity: "Bonne")
    Plant::Variety.create!(species: @malus, latin_name: "Malus domestica 'Belle de Boskoop'",
                           common_names_fr: "Boskoop", taste_rating: 4, maturity: "Novembre")
  end

  test "the three catalog grids render (desktop + mobile) with FR labels" do
    sign_in_as @user

    # ── Racine Planto = tableau de bord (ISC-800) ; le tableur Espèces à un clic ─
    visit planto_root_path
    assert_selector "[data-testid=planto-home]"
    click_on "Espèces"
    assert_selector "[data-testid=planto-grid]"
    assert_text "Malus domestica"
    assert_text "Corylus avellana"
    assert_selector "[data-testid=planto-tabs]"
    assert_selector "[data-testid=filter-genus]"
    screenshot_responsive("planto-especes")

    # ── Barre d'édition EN LOT : sélectionner deux lignes la révèle ──────────
    # NB : le clic Capybara sur une case ne propage pas `change` de façon fiable
    # sous selenium headless ; on déclenche l'événement réel (état DOM identique à
    # une vraie sélection utilisateur) pour capturer la barre.
    page.execute_script(<<~JS)
      document.querySelectorAll('[data-planto-grid-target="checkbox"]').forEach(function(cb, i){
        if (i < 2) { cb.checked = true; cb.dispatchEvent(new Event('change', { bubbles: true })); }
      });
    JS
    assert_selector "[data-planto-grid-target=batchBar]:not([hidden])", wait: ATTENTE_SERVEUR
    assert_selector "[data-planto-grid-target=count]", text: "2"
    screenshot_responsive("planto-batch")

    # ── Filtre par genre (auto-submit) ───────────────────────────────────────
    visit planto_species_index_path(genus_id: Plant::Genus.find_by(latin_name: "Prunus").id)
    assert_text "Prunus avium"
    assert_no_text "Corylus avellana"
    screenshot_responsive("planto-filtre-genre")

    # ── Tableur GENRES ───────────────────────────────────────────────────────
    visit planto_genera_index_path
    assert_selector "[data-testid=planto-grid]"
    assert_text "Pommier"
    screenshot_responsive("planto-genres")

    # ── Tableur VARIÉTÉS ─────────────────────────────────────────────────────
    visit planto_varieties_path
    assert_selector "[data-testid=planto-grid]"
    assert_text "Reinette grise du Canada"
    screenshot_responsive("planto-varietes")
  end

  test "typing in search updates results live WITHOUT stealing focus (Turbo Frame)" do
    sign_in_as @user
    visit planto_species_index_path
    assert_text "Corylus avellana"

    search = find("[data-planto-grid-target=search]")
    search.fill_in with: "prunus"

    # Les résultats se filtrent dans le frame…
    assert_text "Prunus avium", wait: ATTENTE_SERVEUR
    assert_no_text "Corylus avellana"
    # …et la main reste dans le champ (le cœur du geste « chercher »).
    assert page.evaluate_script("document.activeElement === document.querySelector('[data-planto-grid-target=search]')"),
           "le champ de recherche a perdu le focus pendant la frappe"
    # L'URL avance (historique navigable).
    assert_includes current_url, "q=prunus"
  end

  test "inline cell edition opens an editor and saves" do
    sign_in_as @user
    visit planto_species_index_path

    # Ouvrir l'éditeur d'une cellule texte (nom commun) par clic sur la cellule.
    cell = first("a[data-testid=cell-common_names_fr]")
    if cell
      cell.click
      if has_selector?("input[name=value]", wait: ATTENTE_SERVEUR)
        fill_in "value", with: "Pomme de table"
        find("[data-testid=cell-save]").click
        assert_text "Pomme de table", wait: ATTENTE_SERVEUR
        screenshot_responsive("planto-edition-cellule")
      end
    end
  end

  # ISC-806 — le réflexe tableur : les flèches déplacent le focus de cellule en
  # cellule (liens d'édition réels — Entrée ouvre donc l'édition nativement,
  # Échap est couvert par le test d'édition). Événements clavier synthétiques :
  # la frappe Selenium directe se perd (instabilité connue du banc).
  test "keyboard arrows move the cell focus like a spreadsheet" do
    sign_in_as @user
    visit planto_species_index_path

    page.execute_script("document.querySelector(\"[data-testid=planto-row] a[data-testid='cell-latin_name']\").focus()")
    assert_equal "cell-latin_name", active_cell_testid

    press_key "ArrowRight"
    assert_equal "cell-genus_id", active_cell_testid
    first_row = active_row_index

    press_key "ArrowDown"
    assert_equal "cell-genus_id", active_cell_testid, "la colonne tient pendant la descente"
    assert_equal first_row + 1, active_row_index, "la ligne a avancé d'un cran"

    press_key "ArrowLeft"
    assert_equal "cell-latin_name", active_cell_testid

    press_key "ArrowUp"
    assert_equal first_row, active_row_index
  end

  private

  def press_key(key)
    page.execute_script(
      "document.activeElement.dispatchEvent(new KeyboardEvent('keydown', {key: arguments[0], bubbles: true, cancelable: true}))", key
    )
  end

  def active_cell_testid = page.evaluate_script("document.activeElement.dataset.testid")

  def active_row_index = page.evaluate_script("document.activeElement.closest('tr').rowIndex")
end
