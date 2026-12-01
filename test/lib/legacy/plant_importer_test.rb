require "test_helper"

# Phase 7.4 (ISC-226/227) — import du catalogue botanique legacy (`plant_*`) via
# l'étrangleur. Prouve le chemin d'import COMPLET avec des lignes de la forme
# legacy réelle (mêmes clés que le schéma `~/code/terranova`) : chaînage FK par
# LegacyRef, annexes polymorphes (target_type/target_id), rejeu idempotent, et
# réparation différée d'une FK non encore résolue. L'EXTRACTION (lecture SQL de
# la vieille base) est branchée séparément (rake `legacy:plants`).
class Legacy::PlantImporterTest < ActiveSupport::TestCase
  # Jeux de lignes mimant les tables legacy (clé :id = PK legacy).
  def dataset
    {
      contributors: [ { id: 1, name: "Semisto Lab", avatar_url: "", lab_id: "sl-1" } ],
      genera: [
        { id: 10, latin_name: "Malus", common_name: "Pommier", description: "Rosacées.", wikipedia_url: "" },
        { id: 11, latin_name: "Corylus", common_name: "Noisetier", description: "", wikipedia_url: "" }
      ],
      species: [
        { id: 100, genus_id: 10, latin_name: "Malus domestica", common_names_fr: "Pommier commun",
          plant_type: "tree", edible_rating: 4, foliage_type: "deciduous" },
        { id: 101, genus_id: 11, latin_name: "Corylus avellana", common_names_fr: "Noisetier commun",
          plant_type: "shrub", edible_rating: 5 }
      ],
      varieties: [
        { id: 1000, species_id: 100, latin_name: "Malus domestica 'Reinette'", common_names_fr: "Reinette" }
      ],
      common_names: [
        { id: 5000, language: "fr", name: "Pommier", target_type: "Plant::Species", target_id: 100 }
      ],
      references: [
        { id: 6000, reference_type: "wikipedia", title: "Malus", url: "https://x", target_type: "Plant::Genus", target_id: 10 }
      ],
      photos: [
        { id: 7000, url: "https://p", caption: "fleur", role: "flower", target_type: "Plant::Species", target_id: 100, contributor_id: 1 }
      ],
      notes: [
        { id: 8000, content: "Bonne tenue.", language: "fr", target_type: "Plant::Variety", target_id: 1000, contributor_id: 1 }
      ]
    }
  end

  test "importe le catalogue complet et chaîne les FK par LegacyRef" do
    summary = Legacy::PlantImporter.new.run(**dataset)

    # Enregistrements créés.
    assert_equal 2, Plant::Genus.count
    assert_equal 2, Plant::Species.count
    assert_equal 1, Plant::Variety.count
    assert_equal 1, Plant::Contributor.count

    # Chaînage FK (via LegacyRef, jamais la clé legacy).
    malus = Plant::Species.find_by(latin_name: "Malus domestica")
    assert_equal "Malus", malus.genus.latin_name
    assert_equal "Malus domestica 'Reinette'", malus.varieties.sole.latin_name

    # Annexes polymorphes rattachées à la bonne cible.
    assert_equal "Pommier", malus.common_names.sole.name
    assert_equal 1, Plant::Genus.find_by(latin_name: "Malus").references.count
    photo = malus.photos.sole
    assert_equal "flower", photo.role
    assert_equal "Semisto Lab", photo.contributor.name
    assert_equal "Bonne tenue.", Plant::Variety.sole.notes.sole.content.to_s

    # LegacyRef pose l'idempotence.
    assert LegacyRef.for("plant_species", 100)
    assert_equal 2, summary[:genera][:created]
  end

  test "le rejeu est idempotent (zéro doublon)" do
    Legacy::PlantImporter.new.run(**dataset)
    counts = -> { [ Plant::Genus.count, Plant::Species.count, Plant::Variety.count,
                     Plant::CommonName.count, Plant::Photo.count, Plant::Note.count ] }
    before = counts.call

    summary = Legacy::PlantImporter.new.run(**dataset)
    assert_equal before, counts.call, "un 2e run ne doit créer aucun doublon"
    assert_equal 0, summary[:species][:created]
    assert_equal 2, summary[:species][:unchanged]
  end

  test "une FK non encore résolue est différée puis réparée au rejeu" do
    # Importer une espèce dont le genre n'existe pas encore (genus_id orphelin).
    orphan = { id: 200, genus_id: 999, latin_name: "Prunus avium", common_names_fr: "Merisier", plant_type: "tree" }
    Legacy::Plant::SpeciesImporter.new.run([ orphan ])
    assert_nil Plant::Species.find_by(latin_name: "Prunus avium"), "création différée tant que le genre manque"
    assert LegacyUnresolvedRef.exists?(from_table: "plant_species", target_table: "plant_genera", target_legacy_id: 999)

    # Importer le genre manquant, puis rejouer l'espèce → créée + liée.
    Legacy::Plant::GenusImporter.new.run([ { id: 999, latin_name: "Prunus", common_name: "Prunier" } ])
    Legacy::Plant::SpeciesImporter.new.run([ orphan ])
    prunus = Plant::Species.find_by(latin_name: "Prunus avium")
    assert prunus, "réparé au rejeu une fois le genre importé"
    assert_equal "Prunus", prunus.genus.latin_name
  end

  test "la fusion par nom latin enrichit sans écraser la prod vivante" do
    # Une espèce existe déjà (prod vivante) avec un rating renseigné.
    existing = Plant::Species.create!(latin_name: "Malus domestica", common_names_fr: "", plant_type: "tree", edible_rating: 2)

    Legacy::Plant::GenusImporter.new.run([ { id: 10, latin_name: "Malus", common_name: "Pommier" } ])
    Legacy::Plant::SpeciesImporter.new.run([
      { id: 100, genus_id: 10, latin_name: "Malus domestica", common_names_fr: "Pommier commun", plant_type: "tree", edible_rating: 4 }
    ])

    existing.reload
    assert_equal "Pommier commun", existing.common_names_fr, "champ vide → enrichi"
    assert_equal 2, existing.edible_rating, "champ déjà renseigné → jamais écrasé"
    assert_equal 1, Plant::Species.where(latin_name: "Malus domestica").count, "fusion, pas de doublon"
  end
end
