require "application_system_test_case"

# Base de données botanique — vérification à l'écran et captures desktop + mobile.
# La couverture fonctionnelle (facettes, palettes, partage, commentaires) est
# portée par `test/integration/my_semisto_database_test.rb`, qui tourne en une
# seconde ; ici on regarde ce que le membre voit.
class MySemistoDatabaseTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @member = Member.create!(email: "concepteur@example.com", name: "Alice Vermeulen", locale: "fr")
    @member.member_enrollments.create!(hub: hubs(:wallonie)) # le gate du portail

    @genus = Plant::Genus.create!(latin_name: "Amelanchier", common_name: "Amélanchier")
    @amelanchier = Plant::Species.create!(
      genus: @genus, latin_name: "Amelanchier alnifolia", common_names_fr: "Amélanchier à feuilles d'aulne",
      plant_type: "shrub", height_min_cm: 100, height_max_cm: 500, spread_min_cm: 200, spread_max_cm: 400,
      exposures: %w[sun partial-shade], soil_moisture: "moist", hardiness: "zone-5",
      edible_parts: [ "fruit" ], edible_rating: 5, medicinal_rating: 2,
      harvest_months: %w[jun jul], flowering_months: %w[apr may], fruiting_months: %w[jun jul],
      eco_services_provided: %w[mellifere erosion-control], transformations: %w[jam juice dried],
      soil_types: %w[loam sandy], foliage_type: "deciduous", life_cycle: "perennial",
      fertility: "self-fertile", growth_rate: "medium", root_system: "spreading",
      origin: "Amérique du Nord", is_drageonnant: true,
      additional_notes: "Excellent en lisière ; fruits dès la troisième année."
    )
    @sureau = Plant::Species.create!(
      latin_name: "Sambucus nigra", common_names_fr: "Sureau noir", plant_type: "Arbuste",
      exposures: [ "S", "MO" ], edible_parts: [ "Fleurs", "fruit" ], harvest_months: [ "Sep", 9 ],
      hardiness: "-25°C", soil_moisture: "moist", height_max_cm: 600, edible_rating: 4
    )
    @chene = Plant::Species.create!(
      latin_name: "Quercus robur", common_names_fr: "Chêne pédonculé", plant_type: "tree",
      exposures: [ "sun" ], hardiness: "zone-4", height_max_cm: 3500
    )
    Plant::Variety.create!(species: @amelanchier, latin_name: "Amelanchier alnifolia 'Smoky'",
                           taste_rating: 5, maturity: "Mi-juillet", productivity: "Élevée")
    Rails.cache.clear
  end

  def sign_in_portal(member = @member)
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(member))
  end

  # Fige tout ce qui empêche Chrome headless de rendre une image stable : les
  # animations (blobs du shell en boucle infinie) mais aussi les effets composités
  # (flou d'arrière-plan, filtres, ombres portées) sur lesquels la capture cale.
  # Cosmétique de test uniquement — le produit garde ses effets.
  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = `*, *::before, *::after {
        animation: none !important; transition: none !important;
        backdrop-filter: none !important; filter: none !important;
      }
      .my-blob, .my-noise { display: none !important; }`;
      document.head.appendChild(style);
    JS
    sleep 0.3
  end

  # Refonte, étape 8 — la base est gelée : elle quitte le menu, son adresse
  # reste et dit où elle est partie.
  test "the frozen database leaves the portal nav, and still lists the catalogue" do
    sign_in_portal
    assert_no_link I18n.t("my_semisto.nav.database")

    visit my_semisto_database_path
    assert_selector "[data-testid=planto-gel]"
    assert_selector "h1", text: I18n.t("my_semisto.database.title")
    assert_selector "[data-testid=db-species-row]", count: 3
    # Le tiroir de filtres est REPLIÉ par défaut (#696, tri « périmé ») : on
    # l'ouvre par son toggle avant d'asserter sa visibilité.
    find("[data-testid=db-filters-toggle]").click
    assert_selector "[data-testid=db-filters]", wait: ATTENTE_SERVEUR

    freeze_animations
    screenshot_responsive "my-semisto-database-search"
  end

  test "a filtered search shows what it kept and what it filtered from" do
    sign_in_portal
    visit my_semisto_database_path(plant_type: [ "shrub" ], edible_parts: [ "fruit" ])

    assert_selector "[data-testid=db-species-row]", count: 2
    assert_text I18n.t("my_semisto.database.on_total", total: 3)

    freeze_animations
    screenshot_responsive "my-semisto-database-filtered"
  end

  test "the species sheet reads as a designer's sheet" do
    sign_in_portal
    visit my_semisto_database_species_path(@amelanchier)

    assert_selector "h2", text: "Amelanchier alnifolia"
    assert_selector "[data-testid=db-calendar]"
    assert_selector "[data-testid=db-calendar-row]", count: 3 # floraison, fructification, récolte
    assert_selector "[data-testid=db-warning]"
    assert_text "Amelanchier alnifolia 'Smoky'"

    freeze_animations
    screenshot_responsive "my-semisto-database-species"
  end

  test "a palette shows its species and its strata balance" do
    palette = @member.plant_palettes.create!(name: "Lisière nord")
    [ @amelanchier, @sureau, @chene ].each { |sp| palette.add_species(sp, added_by: @member) }
    ami = Member.create!(email: "ami@example.com", name: "Bruno Lenoir", locale: "fr")
    ami.member_enrollments.create!(hub: hubs(:wallonie))
    palette.shares.create!(member: ami, shared_by: @member)

    sign_in_portal
    visit my_semisto_palette_path(palette)

    assert_selector "[data-testid=palette-entries] li", count: 3
    assert_selector "[data-testid=palette-breakdown]"
    assert_selector "[data-testid=palette-shares]", text: "Bruno Lenoir"

    freeze_animations
    screenshot_responsive "my-semisto-database-palette"
  end
end
