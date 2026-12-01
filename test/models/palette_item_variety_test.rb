require "test_helper"

# ISC-221 — la palette pointe le catalogue botanique INTERNE (Planto) plutôt que
# le stub `external_variety_id`, qui n'a jamais eu de consommateur externe.
class PaletteItemVarietyTest < ActiveSupport::TestCase
  setup do
    @species = Plant::Species.create!(latin_name: "Malus domestica", plant_type: "tree")
    @variety = Plant::Variety.create!(species: @species, latin_name: "Malus domestica 'Reinette'",
                                      common_names_fr: "Reinette grise")
  end

  test "an item can stand alone, without any catalogue entry" do
    item = PaletteItem.new(strata: "canopy", name: "Néflier du Japon")

    assert item.valid?
    assert_not item.catalogued?
  end

  test "attaching a variety marks the item as catalogued" do
    item = PaletteItem.create!(strata: "canopy", name: "provisoire", variety: @variety)

    assert item.catalogued?
    assert_equal @variety.id, item.variety_id
  end

  # La variété fait foi sur le nom : deux items rattachés à la même variété ne
  # doivent pas s'écrire différemment.
  test "the variety's latin name wins over free text" do
    item = PaletteItem.create!(strata: "canopy", name: "malus dom.", variety: @variety)

    assert_equal "Malus domestica 'Reinette'", item.name
  end

  test "the common name is filled from the catalogue when left blank" do
    item = PaletteItem.create!(strata: "canopy", name: "x", variety: @variety)

    assert_equal "Reinette grise", item.common_name
  end

  test "a common name typed by the designer is preserved" do
    item = PaletteItem.create!(strata: "canopy", name: "x", common_name: "Pommier du verger haut", variety: @variety)

    assert_equal "Pommier du verger haut", item.common_name
  end

  # Le catalogue est global (ISC-204) : un item de n'importe quel hub peut pointer
  # n'importe quelle variété — c'est le sens d'un référentiel partagé.
  test "detaching a variety leaves the item usable" do
    item = PaletteItem.create!(strata: "canopy", name: "x", variety: @variety)
    item.update!(variety: nil)

    assert item.valid?
    assert_not item.reload.catalogued?
    assert_equal "Malus domestica 'Reinette'", item.name # le nom acquis reste
  end
end
