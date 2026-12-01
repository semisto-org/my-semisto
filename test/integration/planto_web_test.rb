require "test_helper"

# Phase 7 (ISA couche J) — Planto = catalogue botanique GLOBAL présenté comme
# trois TABLEURS (genres / espèces / variétés) façon feuille de calcul : filtres,
# tri, recherche, édition inline + en lot. La LECTURE est ouverte à tout User
# connecté ; l'ÉCRITURE (cell/update/batch) exige le grant global `planto`.
# Ce test couvre le rendu serveur, la garde de grant, l'édition et la traçabilité
# (le comportement JS/visuel vit dans le system test).
class PlantoWebTest < ActionDispatch::IntegrationTest
  # La base est gelée (étape 8) : ces tests éprouvent son écriture.
  setup    { lever_le_gel_des_plantes! }
  teardown { regeler_les_plantes! }

  setup do
    @reader = users(:one)   # aucun grant planto → lecture seule
    @editor = users(:two)   # recevra le grant global planto
    InterfaceGrant.create!(user: @editor, interface: "planto")

    @genus   = Plant::Genus.create!(latin_name: "Malus", common_name: "Pommier")
    @species = Plant::Species.create!(genus: @genus, latin_name: "Malus domestica",
                                      common_names_fr: "Pommier commun", plant_type: "tree",
                                      strate: "canopy", edible_rating: 4)
    @variety = Plant::Variety.create!(species: @species, latin_name: "Malus domestica 'Reinette'",
                                      common_names_fr: "Reinette", taste_rating: 5)
  end

  # ── Lecture ouverte ────────────────────────────────────────────────────────

  test "any signed-in user reads the three grids (no grant needed, FR labels)" do
    sign_in_as @reader
    { planto_species_index_path => "Malus domestica",
      planto_genera_index_path  => "Malus",
      planto_varieties_path     => "Reinette" }.each do |path, needle|
      get path
      assert_response :success, "attendu 200 sur #{path}"
      assert_match needle, response.body
      assert_no_match(/translation missing/i, response.body, "clé i18n manquante sur #{path}")
    end
  end

  test "a reader gets the read-only badge and no edit affordances" do
    sign_in_as @reader
    get planto_species_index_path
    assert_select "[data-testid=planto-readonly]"
    # Le cul-de-sac s'explique : comment obtenir l'accès édition.
    assert_select "[data-testid=planto-readonly-hint]"
    assert_select "[data-planto-grid-target=selectAll]", false, "pas de sélection en lecture seule"
    assert_select "[data-planto-grid-target=checkbox]", false
    # La cellule est un simple texte (pas de lien d'édition).
    assert_select "a[data-testid=cell-latin_name]", false
  end

  test "an editor sees selection checkboxes and an editable cell link" do
    sign_in_as @editor
    get planto_species_index_path
    assert_select "[data-planto-grid-target=selectAll]"
    assert_select "[data-planto-grid-target=checkbox]"
    assert_select "a[data-testid=cell-latin_name]"
  end

  # ── Édition inline (grant-gatée) ─────────────────────────────────────────────

  test "an editor loads a cell form and saves a new value, logging an Event" do
    sign_in_as @editor
    get cell_planto_species_path(@species, field: :common_names_fr)
    assert_response :success
    assert_select "input[name=value]"

    assert_difference -> { Event.where(action: "planto.updated").count }, 1 do
      patch planto_species_path(@species), params: { field: :common_names_fr, value: "Pomme de table" }
    end
    assert_response :success
    assert_equal "Pomme de table", @species.reload.common_names_fr
  end

  test "a reader cannot edit a cell (write gate)" do
    sign_in_as @reader
    patch planto_species_path(@species), params: { field: :common_names_fr, value: "Interdit" }
    assert_not_equal "Interdit", @species.reload.common_names_fr
  end

  # ── Édition en lot ──────────────────────────────────────────────────────────

  test "an editor applies a batch value to selected rows" do
    other = Plant::Species.create!(genus: @genus, latin_name: "Malus sylvestris",
                                   common_names_fr: "Pommier sauvage", plant_type: "tree")
    sign_in_as @editor
    patch batch_planto_species_index_path,
          params: { field: :strate, value: "shrub", ids: [ @species.id, other.id ] }
    assert_equal "shrub", @species.reload.strate
    assert_equal "shrub", other.reload.strate
  end

  # ── Recherche ───────────────────────────────────────────────────────────────
  # Régression : LEFT JOIN + DISTINCT + ORDER BY LOWER(latin_name) plantait sous
  # PostgreSQL (« ORDER BY expressions must appear in select list ») — la
  # recherche 500-ait sur les vraies données. Personne ne testait avec `q`.

  test "searching each grid with q returns 200 and matches (incl. annex common names)" do
    Plant::CommonName.create!(target: @species, language: "wa", name: "Peûmî")
    sign_in_as @reader

    get planto_species_index_path(q: "Pommier commun")
    assert_response :success
    assert_match "Malus domestica", response.body

    # Le nom vernaculaire annexe (toutes langues) trouve aussi la fiche.
    get planto_species_index_path(q: "Peûmî")
    assert_response :success
    assert_match "Malus domestica", response.body

    get planto_varieties_path(q: "Reinette")
    assert_response :success
    assert_match "Reinette", response.body

    get planto_genera_index_path(q: "Pommier")
    assert_response :success
    assert_match "Malus", response.body
  end

  test "search combined with sort stays on its feet (the killer combo)" do
    sign_in_as @reader
    get planto_species_index_path(q: "pommier", sort: "edible", dir: "desc")
    assert_response :success
    assert_match "Malus domestica", response.body
  end

  test "results live inside a Turbo Frame targeted by the toolbar (focus-keeping search)" do
    sign_in_as @reader
    get planto_species_index_path
    assert_select "form[data-turbo-frame=planto-results]"
    assert_select "turbo-frame#planto-results table[data-testid=planto-grid]"
    # Les liens de fiche s'échappent du frame (navigation pleine page).
    assert_select "turbo-frame#planto-results a[data-testid=open-fiche][data-turbo-frame=_top]"
  end

  # ── Fiches (drill-down) ───────────────────────────────────────────────────
  # Avant : species#show n'avait PAS de template HTML (204 No Content). Les trois
  # fiches sont désormais de vraies pages.

  test "the species fiche renders with sections, varieties and annexes" do
    Plant::CommonName.create!(target: @species, language: "en", name: "Apple")
    Plant::Reference.create!(target: @species, reference_type: "website",
                             title: "Malus — PFAF", url: "https://pfaf.org/x", source: "PFAF")
    @species.update!(description: "Arbre fruitier des Rosacées.", height_min_cm: 200, height_max_cm: 1200,
                     flowering_months: %w[apr may], fruiting_months: %w[sep oct],
                     resource_parts: { "edible" => %w[fruit] }, exposures: %w[sun])
    sign_in_as @reader
    get planto_species_path(@species)
    assert_response :success
    assert_select "h1", text: /Malus domestica/
    assert_match "Pommier commun", response.body
    assert_match "Malus domestica &#39;Reinette&#39;", response.body # la variété listée
    assert_select "[data-testid=planto-photos]", false # aucune photo → pas de galerie vide
    assert_match "2–12 m", response.body                # dimension basculée en mètres
    assert_no_match(/translation missing/i, response.body)
  end

  test "the genus fiche lists its species" do
    sign_in_as @reader
    get planto_genera_path(@genus)
    assert_response :success
    assert_select "h1", text: /Malus/
    assert_match "Malus domestica", response.body
  end

  test "the variety fiche shows pomology and links back to its species" do
    @variety.update!(maturity: "Octobre", fruit_size: "Moyen")
    sign_in_as @reader
    get planto_variety_path(@variety)
    assert_response :success
    assert_select "h1", text: /Reinette/
    assert_match "Octobre", response.body
    assert_select "a[href=?]", planto_species_path(@species)
  end

  # ── Ajout (grant-gaté) ────────────────────────────────────────────────────

  test "an editor adds a species and lands on its fiche" do
    sign_in_as @editor
    get new_planto_species_path
    assert_response :success
    assert_select "form input[name='species[latin_name]']"

    assert_difference -> { Plant::Species.count }, 1 do
      post planto_species_index_path, params: {
        species: { latin_name: "Corylus avellana", genus_id: @genus.id, plant_type: "shrub",
                   common_names_fr: "Noisetier", strate: "shrub", edible_rating: 5 } }
    end
    created = Plant::Species.find_by(latin_name: "Corylus avellana")
    assert_redirected_to planto_species_path(created)
    assert_equal "shrub", created.plant_type
  end

  test "adding a species with a blank latin name shows inline errors (no crash)" do
    sign_in_as @editor
    assert_no_difference -> { Plant::Species.count } do
      post planto_species_index_path, params: { species: { latin_name: "", plant_type: "tree" } }
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=planto-form-errors]"
  end

  test "a reader cannot reach the new species form nor create" do
    sign_in_as @reader
    get new_planto_species_path
    assert_redirected_to planto_root_path
    assert_no_difference -> { Plant::Species.count } do
      post planto_species_index_path, params: { species: { latin_name: "Sneaky", plant_type: "tree" } }
    end
  end

  test "an editor adds a genus and a variety" do
    sign_in_as @editor
    assert_difference -> { Plant::Genus.count }, 1 do
      post planto_genera_index_path, params: { genus: { latin_name: "Corylus", common_name: "Noisetier" } }
    end
    assert_difference -> { Plant::Variety.count }, 1 do
      post planto_varieties_path, params: {
        variety: { latin_name: "Malus domestica 'Boskoop'", species_id: @species.id, taste_rating: 4 } }
    end
  end

  # ── Noms vernaculaires (Turbo Stream sur la fiche) ────────────────────────

  test "an editor adds and removes a common name on a fiche (Turbo Stream)" do
    sign_in_as @editor
    assert_difference -> { @species.common_names.count }, 1 do
      post planto_common_names_path, params: {
        common_name: { target_type: "Plant::Species", target_id: @species.id, name: "Apple", language: "en" } },
        as: :turbo_stream
    end
    assert_response :success
    assert_match "turbo-stream", response.body

    cn = @species.common_names.find_by(name: "Apple")
    assert_difference -> { @species.common_names.count }, -1 do
      delete planto_common_name_path(cn), as: :turbo_stream
    end
  end

  test "a reader cannot add a common name" do
    sign_in_as @reader
    assert_no_difference -> { Plant::CommonName.count } do
      post planto_common_names_path, params: {
        common_name: { target_type: "Plant::Species", target_id: @species.id, name: "Nope", language: "en" } }
    end
  end

  # ── Filtre ──────────────────────────────────────────────────────────────────

  test "the species grid filters by genus" do
    quercus = Plant::Genus.create!(latin_name: "Quercus")
    Plant::Species.create!(genus: quercus, latin_name: "Quercus robur", common_names_fr: "Chêne")
    sign_in_as @reader
    get planto_species_index_path(genus_id: @genus.id)
    assert_match "Malus domestica", response.body
    assert_no_match(/Quercus robur/, response.body)
  end

  # ── Tableau de bord (ISC-800) & filtre « critère inconnu » (ISC-801) ────────

  test "the planto root is a completeness dashboard with drill-down links" do
    sign_in_as @reader
    get planto_root_path
    assert_response :success
    assert_select "[data-testid=planto-home]"
    assert_select "[data-testid=level-documented]"
    assert_select "[data-testid=level-partial]"
    assert_select "[data-testid=level-undocumented]"
    # Chaque critère muet mène au tableur pré-filtré.
    assert_select "[data-testid=planto-gaps]"
    assert_select "a[href=?]", planto_species_index_path(unknown: "height")
    assert_no_match(/translation missing/i, response.body)
  end

  test "the dashboard shows the latest contributions feed (ISC-802)" do
    Event.create!(actor: @editor, target: @species, action: "planto.updated", details: { field: "hardiness" })
    Event.create!(actor: @editor, target: @genus, action: "planto.created", details: {})
    sign_in_as @reader
    get planto_root_path
    assert_select "[data-testid=planto-activity-entry]", minimum: 2
    assert_match "a renseigné rusticité sur", response.body
    assert_match "a créé la fiche", response.body
    # La fiche citée est un lien vers elle-même.
    assert_select "[data-testid=planto-activity] a[href=?]", planto_species_path(@species)
  end

  test "the dashboard lists genus completion worksites sorted by payoff (ISC-807)" do
    # Malus : 1 documentée (audited) + 2 muettes ; Quercus : 1 muette. Malus d'abord.
    @species.update!(audited_at: Time.current, height_max_cm: 800)
    Plant::Species.create!(genus: @genus, latin_name: "Malus sylvestris")
    Plant::Species.create!(genus: @genus, latin_name: "Malus floribunda")
    quercus = Plant::Genus.create!(latin_name: "Quercus")
    Plant::Species.create!(genus: quercus, latin_name: "Quercus robur")
    sign_in_as @reader
    get planto_root_path
    assert_select "[data-testid=planto-workbench]"
    assert_select "[data-testid=workbench-genus]", minimum: 2
    # Le genre le plus troué mène au tableur filtré.
    assert_select "[data-testid=workbench-open-#{@genus.id}][href=?]", planto_species_index_path(genus_id: @genus.id)
    assert_match "1 / 3 documentées", response.body
    assert_no_match(/translation missing/i, response.body)
  end

  test "the species grid filters on an unknown design criterion" do
    @species.update!(height_max_cm: 800) # Malus sait sa hauteur
    Plant::Species.create!(genus: @genus, latin_name: "Malus sylvestris", common_names_fr: "Pommier sauvage")
    sign_in_as @reader
    get planto_species_index_path(unknown: "height")
    assert_response :success
    assert_match "Malus sylvestris", response.body
    assert_no_match(/Malus domestica</, response.body)
    # Le chip est visible et retirable.
    assert_select "[data-testid=filter-unknown]"
    assert_select "[data-testid=filter-unknown-remove]"
  end

  test "an unknown filter outside the closed field list is ignored" do
    sign_in_as @reader
    get planto_species_index_path(unknown: "delete_me;drop")
    assert_response :success
    assert_match "Malus domestica", response.body
    assert_select "[data-testid=filter-unknown]", count: 0
  end
end
