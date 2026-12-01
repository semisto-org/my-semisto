require "test_helper"

# Le vocabulaire canonique est le socle de la recherche botanique : si « S » ne se
# ramène pas à « soleil », un cinquième des fiches disparaît d'un filtre sans que
# personne ne s'en aperçoive. Ces tests figent les ramenées qui comptent.
class Plant::VocabularyTest < ActiveSupport::TestCase
  test "normalisation ignores accents, case, hyphens and underscores" do
    assert_equal "ombre legere", Plant::Vocabulary.normalize("Ombre légère")
    assert_equal "erosion control", Plant::Vocabulary.normalize("erosion_control")
    assert_equal "erosion control", Plant::Vocabulary.normalize("erosion-control")
    assert_equal "ground cover", Plant::Vocabulary.normalize("  Ground   Cover ")
  end

  test "plant types written in French land on the canonical key" do
    { "tree" => %w[tree Arbre arbres], "shrub" => [ "shrub", "Arbuste", "arbustes" ],
      "herbaceous" => [ "herbaceous", "Herbacée", "herbacee" ],
      "ground-cover" => [ "ground-cover", "Couvre-sol", "couvresol" ],
      "climber" => [ "climber", "Grimpante", "vine" ] }.each do |key, writings|
      writings.each do |raw|
        assert_equal key, Plant::Vocabulary.canonical(:plant_type, raw), "#{raw.inspect} → #{key}"
      end
    end
  end

  test "legacy exposure codes resolve" do
    assert_equal "sun", Plant::Vocabulary.canonical(:exposures, "S")
    assert_equal "partial-shade", Plant::Vocabulary.canonical(:exposures, "MO")
    assert_equal "partial-shade", Plant::Vocabulary.canonical(:exposures, "Ombre légère")
    assert_equal "shade", Plant::Vocabulary.canonical(:exposures, "O")
  end

  test "edible parts written in French resolve" do
    assert_equal "leaf", Plant::Vocabulary.canonical(:edible_parts, "Feuilles")
    assert_equal "leaf", Plant::Vocabulary.canonical(:edible_parts, "Jeunes feuilles")
    assert_equal "root", Plant::Vocabulary.canonical(:edible_parts, "Tubercule")
    assert_equal "bark", Plant::Vocabulary.canonical(:edible_parts, "Écorce interne")
  end

  test "an unknown writing returns nil rather than a wrong bucket" do
    assert_nil Plant::Vocabulary.canonical(:plant_type, "dragon")
    assert_nil Plant::Vocabulary.canonical(:exposures, "")
  end

  test "months resolve from every writing seen in the catalogue" do
    { "sep" => [ "sep", "Sep", "september", "Septembre", 9, "9" ],
      "aug" => [ "aug", "Août", "août", "august", 8 ],
      "jan" => [ "jan", "Janvier", "january", 1 ] }.each do |key, writings|
      writings.each { |raw| assert_equal key, Plant::Vocabulary.canonical_month(raw), "#{raw.inspect} → #{key}" }
    end
    assert_nil Plant::Vocabulary.canonical_month("13")
    assert_nil Plant::Vocabulary.canonical_month("")
  end

  test "hardiness reads zones and temperatures the same way" do
    assert_equal 5, Plant::Vocabulary.canonical_zone("zone-5")
    assert_equal 5, Plant::Vocabulary.canonical_zone("-25°C")
    assert_equal 7, Plant::Vocabulary.canonical_zone("-15°C")
    assert_equal 8, Plant::Vocabulary.canonical_zone("-7°C")
    # Une plage annonce la borne la plus froide : c'est elle qui décide.
    assert_equal 6, Plant::Vocabulary.canonical_zone("-16°C à -18°C")
    assert_equal 4, Plant::Vocabulary.canonical_zone("-25/-30°C (USDA 4)")
    assert_nil Plant::Vocabulary.canonical_zone("rustique")
  end

  test "zone boundaries follow the USDA scale" do
    # Zone 5 court de -28,9 à -23,3 °C.
    assert_equal 5, Plant::Vocabulary.zone_for_temperature(-25)
    assert_equal 4, Plant::Vocabulary.zone_for_temperature(-31)
    assert_equal 6, Plant::Vocabulary.zone_for_temperature(-22)
  end

  test "variants are read from the data, not from a frozen list" do
    Rails.cache.clear
    Plant::Species.create!(latin_name: "Testus unus", plant_type: "Arbuste")
    Plant::Species.create!(latin_name: "Testus duo", plant_type: "shrub")

    variants = Plant::Vocabulary.variants_in_data(:plant_type, "shrub")
    assert_includes variants, "Arbuste"
    assert_includes variants, "shrub"
  end

  test "unmapped surfaces writings no key claims" do
    Rails.cache.clear
    Plant::Species.create!(latin_name: "Testus tres", plant_type: "champignon géant")
    assert_includes Plant::Vocabulary.unmapped(:plant_type), "champignon géant"
  end
end
