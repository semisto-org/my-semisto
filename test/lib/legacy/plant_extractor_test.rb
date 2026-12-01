require "test_helper"

# Phase 7.4 — l'extracteur transforme les lignes de la vieille base (SELECT *) en
# la forme attendue par l'importeur. Testé avec une connexion INJECTÉE (aucune
# vraie base) : on prouve le pass-through + le branchement extracteur → importeur.
class Legacy::PlantExtractorTest < ActiveSupport::TestCase
  # Fausse connexion : renvoie des lignes (clés string, comme pg) par table.
  class FakeConnection
    def initialize(by_table) = @by_table = by_table

    def select_all(sql)
      table = sql[/FROM (\w+)/, 1]
      Result.new(@by_table.fetch(table, []))
    end

    Result = Struct.new(:rows) { def to_a = rows }
  end

  def fake
    FakeConnection.new(
      "plant_contributors" => [ { "id" => 1, "name" => "Lab", "avatar_url" => "" } ],
      "plant_genera"       => [ { "id" => 10, "latin_name" => "Malus", "common_name" => "Pommier" } ],
      "plant_species"      => [ { "id" => 100, "genus_id" => 10, "latin_name" => "Malus domestica",
                                  "common_names_fr" => "Pommier", "plant_type" => "tree" } ],
      "plant_varieties"    => [],
      "plant_common_names" => [ { "id" => 5000, "language" => "fr", "name" => "Pommier",
                                  "target_type" => "Plant::Species", "target_id" => 100 } ],
      "plant_references"   => [],
      "plant_photos"       => [],
      "plant_notes"        => []
    )
  end

  test "collections renvoie une entrée par table, clés symbolisées" do
    collections = Legacy::PlantExtractor.new(connection: fake).collections
    assert_equal Legacy::PlantExtractor::TABLES.keys.sort, collections.keys.sort
    genus = collections[:genera].first
    assert_equal 10, genus[:id]               # symbolisé
    assert_equal "Malus", genus[:latin_name]
    assert_equal 100, collections[:common_names].first[:target_id]
  end

  test "extracteur → importeur : le catalogue est peuplé de bout en bout" do
    summary = Legacy::PlantImporter.new.run(**Legacy::PlantExtractor.new(connection: fake).collections)
    assert_equal 1, Plant::Genus.count
    assert_equal 1, Plant::Species.count
    assert_equal "Malus", Plant::Species.sole.genus.latin_name
    assert_equal "Pommier", Plant::Species.sole.common_names.sole.name
    assert_equal 1, summary[:species][:created]
  end

  test "sans LEGACY_DATABASE_URL, la connexion par défaut lève une erreur claire" do
    ENV.delete("LEGACY_DATABASE_URL")
    error = assert_raises(ArgumentError) { Legacy::PlantExtractor.new }
    assert_match(/LEGACY_DATABASE_URL/, error.message)
  end
end
