require "test_helper"

# 7b.4-V1 T4b — le latin complet d'une variété : le catalogue porte souvent le
# seul cultivar (« Titania ») ; l'adoption de nom d'un PaletteItem doit composer
# « Espèce 'Cultivar' », jamais recopier le cultivar nu.
class PlantVarietyFullNameTest < ActiveSupport::TestCase
  test "full_latin_name composes species and bare cultivar" do
    species = Plant::Species.create!(latin_name: "Ribes nigrum")
    assert_equal "Ribes nigrum 'Titania'", Plant::Variety.create!(latin_name: "Titania", species:).full_latin_name
  end

  test "an already-complete latin name stays as-is" do
    species = Plant::Species.create!(latin_name: "Akebia quinata")
    assert_equal "Akebia quinata Alba", Plant::Variety.create!(latin_name: "Akebia quinata Alba", species:).full_latin_name
  end

  test "an orphan variety keeps its own name" do
    assert_equal "Mystère", Plant::Variety.create!(latin_name: "Mystère").full_latin_name
  end

  test "a palette item adopting a variety takes the full name" do
    species = Plant::Species.create!(latin_name: "Ribes nigrum")
    variety = Plant::Variety.create!(latin_name: "Titania", species:)
    item = PaletteItem.new(name: "brouillon", strata: "shrub", variety:)
    item.valid?
    assert_equal "Ribes nigrum 'Titania'", item.name
  end
end
