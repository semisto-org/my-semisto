require "test_helper"

# Le double encodage jsonb est un défaut silencieux : la lecture Ruby renvoie une
# chaîne d'allure correcte, mais PostgreSQL voit un `string` et tout opérateur de
# tableau cesse de matcher. C'est ce qui faisait répondre « 0 espèce » à
# « comestible : fruit » sur 1113 fiches de production qui en portaient 207.
class Plant::JsonbStructureTest < ActiveSupport::TestCase
  test "a JSON string assigned to a jsonb column is stored as structure" do
    species = Plant::Species.create!(latin_name: "Testus unus", plant_type: "shrub",
                                     edible_parts: '["fruit","leaf"]')
    assert_equal %w[fruit leaf], species.reload.edible_parts

    # Et PostgreSQL le voit bien comme un tableau — c'est là que tout se joue.
    type = Plant::Species.connection.select_value(
      "SELECT jsonb_typeof(edible_parts) FROM plant_species WHERE id = #{species.id}"
    )
    assert_equal "array", type
  end

  test "structures and empties pass through untouched" do
    species = Plant::Species.create!(latin_name: "Testus duo", plant_type: "shrub",
                                     edible_parts: [ "fruit" ], toxicity: { "seeds" => "cyanogenic" })
    assert_equal [ "fruit" ], species.reload.edible_parts
    assert_equal({ "seeds" => "cyanogenic" }, species.toxicity)

    species.edible_parts = nil
    assert_equal [], species.edible_parts
  end

  test "free text that is not JSON is kept rather than lost" do
    species = Plant::Species.new(latin_name: "Testus tres", plant_type: "shrub")
    species.exposures = "plein soleil"
    assert_equal "plein soleil", species.exposures
  end

  test "a doubly-encoded row is invisible to facet search until normalised" do
    species = Plant::Species.create!(latin_name: "Testus quattuor", plant_type: "shrub")
    # On force le défaut tel que l'import legacy le produisait, en contournant le
    # modèle — c'est exactement ce qui s'est passé en production.
    Plant::Species.connection.execute(
      "UPDATE plant_species SET edible_parts = '\"[\\\"fruit\\\"]\"'::jsonb WHERE id = #{species.id}"
    )
    Rails.cache.clear
    assert_equal "string", Plant::Species.connection.select_value(
      "SELECT jsonb_typeof(edible_parts) FROM plant_species WHERE id = #{species.id}"
    )
    assert_empty Plant::SpeciesSearch.new({ edible_parts: [ "fruit" ] }).results.where(id: species.id)

    # La normalisation de la migration la rend de nouveau trouvable.
    Plant::Species.connection.execute(<<~SQL.squish)
      UPDATE plant_species SET edible_parts = (edible_parts #>> '{}')::jsonb
      WHERE jsonb_typeof(edible_parts) = 'string' AND (edible_parts #>> '{}') ~ '^\\s*[\\[{]'
    SQL
    Rails.cache.clear
    assert_includes Plant::SpeciesSearch.new({ edible_parts: [ "fruit" ] }).results, species
  end
end
