require "test_helper"

# 7b.4-V1.x T5 (ISC-523/524) — le moteur de croissance et la provenance de ses
# données. Ce banc tient les INVARIANTS, pas des valeurs magiques : un jardin
# planté hier est à zéro, il ne dépasse jamais l'adulte, il ne recule jamais, et
# une valeur par défaut se déclare comme telle.
class GrowthModelTest < ActiveSupport::TestCase
  # ── La fraction de maturité ────────────────────────────────────────────────
  test "l'année 0 vaut zéro, la maturité vaut un, et rien ne dépasse" do
    assert_equal 0.0, GrowthModel.maturity_fraction(0, 25)
    assert_equal 0.0, GrowthModel.maturity_fraction(-3, 25)
    assert_in_delta 1.0, GrowthModel.maturity_fraction(25, 25), 0.001
    assert_equal 1.0, GrowthModel.maturity_fraction(60, 25), "une plante ne dépasse pas sa taille adulte"
  end

  test "la croissance est monotone" do
    values = (0..30).map { |y| GrowthModel.maturity_fraction(y, 25) }
    values.each_cons(2) { |a, b| assert_operator b, :>=, a, "le jardin ne rétrécit jamais" }
  end

  test "un arbre lent est loin derrière une vivace au même âge" do
    tree = GrowthModel.maturity_fraction(5, 25)
    perennial = GrowthModel.maturity_fraction(5, 2)
    assert_operator perennial, :>, tree
    assert_operator tree, :<, 0.35, "à 5 ans un arbre de 25 ans de maturité est encore jeune"
  end

  test "un délai de maturité absent ne fait pas exploser le modèle" do
    assert_equal 0.0, GrowthModel.maturity_fraction(5, 0)
    assert_equal 0.0, GrowthModel.maturity_fraction(5, nil)
  end

  # ── Le couvert ─────────────────────────────────────────────────────────────
  test "le couvert d'un patch croît avec l'année et sature sans jamais atteindre 1" do
    specimens = [ { density: 0.05, maturity_years: 25, spread_m: 8.0 } ]
    an1 = GrowthModel.patch_cover(year: 1, specimens: specimens)
    an10 = GrowthModel.patch_cover(year: 10, specimens: specimens)
    an25 = GrowthModel.patch_cover(year: 25, specimens: specimens)

    assert_operator an1, :<, an10
    assert_operator an10, :<, an25
    assert_operator an25, :<, 1.0, "le recouvrement poissonien sature, il ne fait jamais 100 %"
    # 0,05 plant/m² × π × 4² = 2,51 → 1 − e^-2,51 = 0,919
    assert_in_delta 0.919, an25, 0.005
  end

  test "un patch vide a un couvert nul" do
    assert_equal 0.0, GrowthModel.patch_cover(year: 10, specimens: [])
    assert_equal 0.0, GrowthModel.patch_cover(year: 10, specimens: [ { density: 0, maturity_years: 5, spread_m: 2 } ])
  end

  test "le couvert global est pondéré par les surfaces, pas par le nombre de patches" do
    patches = [ { area_m2: 300, cover: 0.9 }, { area_m2: 5, cover: 0.1 } ]
    global = GrowthModel.global_cover(patches)
    assert_in_delta 0.887, global, 0.005
    assert_operator global, :>, 0.5, "un petit patch ouvert ne doit pas plomber un grand patch fermé"
    assert_equal 0.0, GrowthModel.global_cover([])
  end

  test "les quatre états du couvert suivent les bornes du PRD" do
    assert_equal "open", GrowthModel.cover_state(0.29)
    assert_equal "closing", GrowthModel.cover_state(0.30)
    assert_equal "closing", GrowthModel.cover_state(0.64)
    assert_equal "almost_closed", GrowthModel.cover_state(0.65)
    assert_equal "closed", GrowthModel.cover_state(0.85)
    assert_equal "closed", GrowthModel.cover_state(1.0)
  end

  # ── La provenance des données (ISC-523) ────────────────────────────────────
  test "la variété prime sur l'espèce, qui prime sur le défaut de strate" do
    genus = Plant::Genus.create!(latin_name: "Malus")
    species = Plant::Species.create!(genus: genus, latin_name: "Malus domestica",
                                     maturity_years: 12, production_start_year: 4)
    variety = Plant::Variety.create!(species: species, latin_name: "'Reinette'", maturity_years: 8)

    by_variety = PlantGrowth.maturity(strata: "canopy", species: species, variety: variety)
    assert_equal [ 8, :variety ], [ by_variety.years, by_variety.source ]
    assert_not by_variety.indicative?, "une valeur saisie n'est pas indicative"

    by_species = PlantGrowth.maturity(strata: "canopy", species: species, variety: nil)
    assert_equal [ 12, :species ], [ by_species.years, by_species.source ]

    # La variété ne porte pas l'année de production : on retombe sur l'espèce.
    production = PlantGrowth.production_start(strata: "canopy", species: species, variety: variety)
    assert_equal [ 4, :species ], [ production.years, production.source ]
  end

  test "sans donnée, le défaut de strate s'applique ET se déclare indicatif" do
    default = PlantGrowth.maturity(strata: "shrub", species: nil, variety: nil)
    assert_equal [ 5, :strata_default ], [ default.years, default.source ]
    assert default.indicative?, "un défaut doit se signaler — le modèle reste indicatif"

    unknown = PlantGrowth.maturity(strata: "strate_inventée", species: nil, variety: nil)
    assert_equal 5, unknown.years, "une strate inconnue ne fait pas planter la simulation"
  end

  test "la vitesse de croissance de Planto module le défaut, en deux langues" do
    genus = Plant::Genus.create!(latin_name: "Sambucus")
    quick = Plant::Species.create!(genus: genus, latin_name: "Sambucus nigra", growth_rate: "Rapide")
    slow = Plant::Species.create!(genus: genus, latin_name: "Sambucus racemosa", growth_rate: "slow-start")

    vite = PlantGrowth.maturity(strata: "shrub", species: quick, variety: nil)
    the_slow = PlantGrowth.maturity(strata: "shrub", species: slow, variety: nil)

    assert_equal :growth_rate, vite.source
    assert_operator vite.years, :<, 5
    assert_operator the_slow.years, :>, 5
    assert vite.indicative?, "dérivée d'une vitesse, la valeur reste indicative"
  end

  test "la largeur adulte vient de Planto, ou du défaut de strate" do
    genus = Plant::Genus.create!(latin_name: "Corylus")
    measured = Plant::Species.create!(genus: genus, latin_name: "Corylus avellana",
                                     spread_min_cm: 300, spread_max_cm: 500)
    assert_in_delta 4.0, PlantGrowth.adult_spread_m(strata: "shrub", species: measured), 0.001
    assert_in_delta 1.5, PlantGrowth.adult_spread_m(strata: "shrub", species: nil), 0.001

    one_single = Plant::Species.create!(genus: genus, latin_name: "Corylus maxima", spread_max_cm: 600)
    assert_in_delta 6.0, PlantGrowth.adult_spread_m(strata: "shrub", species: one_single), 0.001
  end
end
