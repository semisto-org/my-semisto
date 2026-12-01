require "application_system_test_case"

# Phase 7 — captures des FICHES botaniques (drill-down) : espèce riche, genre,
# variété. Desktop + mobile pour la PR. Le geste « consulter une fiche » du
# botaniste : de la liste à la fiche, tout doit être lisible et chaud.
class PlantoFicheTest < ApplicationSystemTestCase
  # La base est gelée (étape 8) : ces tests éprouvent son écriture.
  setup    { lever_le_gel_des_plantes! }
  teardown { regeler_les_plantes! }

  setup do
    @user = users(:one)
    genus = Plant::Genus.create!(latin_name: "Malus", common_name: "Pommier",
                                 description: "Genre d'arbres et arbustes fruitiers de la famille des Rosacées, cultivés pour leurs pommes.")

    @species = Plant::Species.create!(
      genus: genus, latin_name: "Malus domestica", common_names_fr: "Pommier commun",
      description: "Arbre fruitier caduc, cœur des vergers d'Europe tempérée. Port arrondi, floraison blanc rosé au printemps, pommes à l'automne.",
      plant_type: "tree", strate: "canopy", life_cycle: "perennial",
      edible_rating: 5, medicinal_rating: 2, is_native_belgium: false,
      height_min_cm: 200, height_max_cm: 1200, spread_min_cm: 300, spread_max_cm: 800,
      growth_rate: "medium", foliage_type: "deciduous", foliage_color: "green",
      hardiness: "-30°C", soil_moisture: "moist", soil_richness: "rich",
      exposures: %w[sun partial-shade], soil_types: %w[loam clay], soil_ph: %w[neutral],
      fertility: "self-sterile", pollination_type: "insect",
      eco_services_provided: %w[bird-habitat beneficial-insects],
      resource_parts: { "edible" => %w[fruit], "sensory" => %w[dye], "animal" => %w[browsed] },
      transformations: %w[jam juice cooked dried],
      flowering_months: %w[apr may], fruiting_months: %w[sep oct], harvest_months: %w[sep oct nov],
      pruning_months: %w[jan feb])

    @species.silhouette_illustration.attach(
      io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
      filename: "malus.png", content_type: "image/png")

    %w[Apple Manzano Kulturapfel Appelboom].zip(%w[en es de nl]).each do |name, lang|
      Plant::CommonName.create!(target: @species, language: lang, name: name)
    end
    Plant::Reference.create!(target: @species, reference_type: "website",
                             title: "Malus domestica — Plants For A Future", url: "https://pfaf.org/x", source: "PFAF")
    Plant::Reference.create!(target: @species, reference_type: "website",
                             title: "Pommier — Wikipédia", url: "https://fr.wikipedia.org/wiki/Pommier", source: "Wikipédia")

    @variety = Plant::Variety.create!(species: @species, latin_name: "Malus domestica 'Reinette grise'",
                                      common_names_fr: "Reinette grise du Canada", taste_rating: 5,
                                      maturity: "Octobre", fruit_size: "Moyen", productivity: "Bonne",
                                      disease_resistance: "Bonne (tavelure)", storage_life: "Jusqu'en mars",
                                      description: "Ancienne variété rustique à la peau grise et rugueuse, chair fine et parfumée.")
    Plant::Variety.create!(species: @species, latin_name: "Malus domestica 'Belle de Boskoop'",
                           common_names_fr: "Boskoop", taste_rating: 4, maturity: "Novembre")
  end

  test "species fiche renders rich, calm, and captures desktop + mobile" do
    sign_in_as @user
    visit planto_species_path(@species)

    assert_selector "h1", text: "Malus domestica"
    assert_text "Pommier commun"
    assert_selector "[data-testid=planto-silhouette]"
    assert_text "2–12 m"                     # section Port & croissance (dimension en mètres)
    assert_text "Autostérile"                # section Écosystème
    assert_text "Reinette grise du Canada"   # variété listée
    assert_text "Plants For A Future"        # section Références
    screenshot_fullpage("planto-fiche-espece")
  end

  test "genus fiche lists species" do
    sign_in_as @user
    visit planto_genera_path(@species.genus)
    assert_selector "h1", text: "Malus"
    assert_text "Malus domestica"
    screenshot_responsive("planto-fiche-genre")
  end

  test "variety fiche shows pomology" do
    sign_in_as @user
    visit planto_variety_path(@variety)
    assert_selector "h1", text: "Reinette grise"
    assert_text "Octobre"
    assert_text "Malus domestica" # retour à l'espèce
    screenshot_responsive("planto-fiche-variete")
  end
end
