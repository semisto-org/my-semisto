require "test_helper"

# Le terrain qui répond au référentiel : les plants réellement mis en terre,
# rattachés à leur fiche par le NOM SCIENTIFIQUE (les identifiants des deux bases
# n'ont aucun rapport).
class Plant::SpecimenImportTest < ActiveSupport::TestCase
  setup do
    @amelanchier = Plant::Species.create!(latin_name: "Amelanchier alnifolia", height_max_cm: 500)
    @smoky = Plant::Variety.create!(species: @amelanchier, latin_name: "Amelanchier alnifolia 'Smoky'")
  end

  def row(overrides = {})
    {
      "legacy_id" => "1", "species_latin_name" => "Amelanchier alnifolia", "variety_latin_name" => nil,
      "name" => "Amélanchier haie nord", "planting_date" => "2021-03-14", "health_status" => "",
      "status" => "Planté", "quantity" => 3, "location_name" => "Les 4 Sources",
      "zone_name" => "4S-Pré-verger", "nursery_source" => "Hamblenne", "altitude" => nil, "notes" => ""
    }.merge(overrides)
  end

  test "l'import rattache par le nom scientifique, quelle que soit la casse" do
    result = Plant::SpecimenImport.call([ row("species_latin_name" => "  amelanchier ALNIFOLIA ") ])

    assert_equal 1, result.imported
    assert_empty result.unmatched
    assert_equal @amelanchier, Plant::Specimen.sole.species
  end

  test "le cultivar est rattaché quand il existe" do
    Plant::SpecimenImport.call([ row("variety_latin_name" => "Amelanchier alnifolia 'Smoky'") ])

    assert_equal @smoky, Plant::Specimen.sole.variety
  end

  test "rejouer l'import met à jour au lieu de dupliquer" do
    Plant::SpecimenImport.call([ row ])
    Plant::SpecimenImport.call([ row("status" => "Mort") ])

    assert_equal 1, Plant::Specimen.count
    assert_equal "Mort", Plant::Specimen.sole.status
  end

  test "ce qui ne se rattache pas est compté et nommé, jamais avalé" do
    result = Plant::SpecimenImport.call([ row, row("legacy_id" => "2", "species_latin_name" => "Chrysanthemum coronarium") ])

    assert_equal 1, result.imported
    assert_equal({ "Chrysanthemum coronarium" => 1 }, result.unmatched)
    assert_equal 1, result.unmatched_rows
  end

  test "la fiche agrège le terrain sans inventer de taux de survie" do
    Plant::SpecimenImport.call([
      row,
      row("legacy_id" => "2", "quantity" => nil, "location_name" => "Aux Griants-Bioul",
          "planting_date" => "2019-11-02", "health_status" => "Sain"),
      row("legacy_id" => "3", "quantity" => nil, "status" => "Mort", "location_name" => "Les 4 Sources"),
      row("legacy_id" => "4", "quantity" => nil, "status" => "Sur plan", "location_name" => "Daverdisse")
    ])

    field = Plant::FieldRecord.new(@amelanchier)
    assert field.any?
    # 3 plants sur la première ligne, puis 1 par ligne sans quantité.
    assert_equal 6, field.plant_count
    assert_equal 3, field.places.size
    assert_equal [ "Les 4 Sources", 2 ], field.places.first
    assert_equal 2019, field.first_planted_on.year
    assert_equal 1, field.healthy_count
    assert_equal 1, field.gone_count
    assert_equal 1, field.planned_count
  end

  test "une espèce sans spécimen ne raconte rien" do
    autre = Plant::Species.create!(latin_name: "Quercus robur")

    assert_not Plant::FieldRecord.new(autre).any?
  end
end
