require "test_helper"

# Réponse 12 de Michael (2026-08-12) — « Taille et Productivité se LISENT dans
# Planto plutôt que de se ressaisir. » Ce que ce banc tient : la cascade (saisie
# > catalogue), l'origine déclarée, et la lecture des mois écrits de six façons
# différentes dans le catalogue réel.
class PlantTraitsTest < ActiveSupport::TestCase
  def item(pruning: nil, productivity: nil, species: nil, variety: nil)
    PaletteItem.new(name: "Malus domestica", strata: "sub_canopy",
                    pruning: pruning, productivity: productivity,
                    plant_species: species, variety: variety)
  end

  def species(months)
    Plant::Species.create!(latin_name: "Malus domestica #{SecureRandom.hex(3)}", plant_type: "tree",
                           pruning_months: months)
  end

  test "la taille vient du catalogue quand personne ne l'a écrite" do
    line = PlantTraits.pruning(item(species: species(%w[nov dec])))
    assert_equal [ "taille en novembre, décembre", :species ], [ line.value, line.source ]
    assert_equal "Fiche espèce :", line.origin_label
  end

  # Les mois du catalogue sont écrits de six façons — c'est la réalité des
  # vagues d'import, pas une hypothèse.
  test "les écritures hétérogènes des mois se lisent toutes" do
    { %w[avril mai] => "taille en avril, mai",
      %w[mar apr] => "taille en mars, avril",
      [ 3 ] => "taille en mars",
      [ 11, 12, 1, 2 ] => "taille en novembre, décembre, janvier, février",
      %w[july august] => "taille en juillet, août" }.each do |raw, expected|
      assert_equal expected, PlantTraits.pruning(item(species: species(raw))).value, raw.inspect
    end
  end

  # « nov, dec, jan, feb » est une FENÊTRE d'hiver : la trier par numéro de mois
  # la casserait en deux.
  test "l'ordre de la source est gardé" do
    assert_equal "taille en novembre, décembre, janvier, février",
                 PlantTraits.pruning(item(species: species([ 11, 12, 1, 2 ]))).value
  end

  test "ce qui est écrit à la main gagne, et le catalogue reste lisible à côté" do
    sp = species(%w[nov dec])
    entered = item(pruning: "1/3 des vieux bois chaque hiver", species: sp)
    assert_equal [ "1/3 des vieux bois chaque hiver", :typed ], [ PlantTraits.pruning(entered).value, PlantTraits.pruning(entered).source ]
    assert_equal "taille en novembre, décembre", PlantTraits.catalogue_pruning(entered).value,
                 "on doit pouvoir voir ce qu'on a écarté"
  end

  # La productivité est une propriété de CULTIVAR : un specimen rattaché à
  # l'espèce seule n'en hérite pas — et n'invente rien.
  test "la productivité vient de la variété, jamais de l'espèce" do
    sp = species([])
    variety = Plant::Variety.create!(species: sp, latin_name: "Reinette", productivity: "élevée")
    assert_equal [ "élevée", :variety ], [ PlantTraits.productivity(item(variety: variety)).value,
                                           PlantTraits.productivity(item(variety: variety)).source ]
    assert_not PlantTraits.productivity(item(species: sp)).known?
  end

  # `I18n.t("strata.")` ramène le HASH de toutes les strates : un specimen
  # legacy sans strate affichait « {:canopy=>"Canopée", … } » à l'écran.
  test "un specimen sans strate le dit, au lieu d'afficher le hash des strates" do
    assert_equal "Strate non renseignée", PaletteItem.new(strata: nil).strata_label
    assert_equal "Strate non renseignée", PaletteItem.strata_label("")
    assert_equal "Arbustive", PaletteItem.new(strata: "shrub").strata_label
  end

  test "un specimen sans catalogue ne raconte rien" do
    assert_not PlantTraits.pruning(item).known?
    assert_not PlantTraits.productivity(item).known?
    assert_nil PlantTraits.pruning(item).origin_label
  end
end
