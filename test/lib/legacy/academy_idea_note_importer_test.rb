require "test_helper"

# Phase 6b.4 — Legacy::Academy::IdeaNoteImporter (academy_idea_notes → IdeaNote).
# Lignes legacy SYNTHÉTIQUES inline (patron academy_importer_test). Hub cible :
# hubs(:wallonie).
class LegacyAcademyIdeaNoteImporterTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  def importer = Legacy::Academy::IdeaNoteImporter.new(hub: @hub)

  def idea_row(overrides = {})
    { id: 1, category: "subject", content: "Contenu de l'idée",
      title: "Syntropie en milieu urbain", tags: [ "Idée" ],
      created_at: Time.zone.parse("2024-02-26 12:06:09"),
      updated_at: Time.zone.parse("2024-03-30 03:19:00") }.merge(overrides)
  end

  # --- Création + mapping ----------------------------------------------------

  test "importe une idée : mapping des champs + hub + LegacyRef" do
    report = nil
    assert_difference -> { IdeaNote.count } => 1, -> { LegacyRef.count } => 1 do
      report = importer.run([ idea_row ])
    end
    assert_equal 1, report.created
    note = IdeaNote.find_by(title: "Syntropie en milieu urbain")
    assert_equal @hub, note.hub
    assert_equal "subject", note.category
    assert_equal "Contenu de l'idée", note.content
    assert_equal [ "Idée" ], note.tags
    assert_equal note, LegacyRef.for("academy_idea_notes", 1).new_record
  end

  test "content/category vides retombent sur les défauts NOT NULL du modèle" do
    importer.run([ idea_row(id: 2, content: "", category: "other", tags: []) ])
    note = LegacyRef.for("academy_idea_notes", 2).new_record
    assert_equal "", note.content
    assert_equal "other", note.category
    assert_equal [], note.tags
  end

  # --- Tags jsonb : Array OU chaîne JSON, jamais split(",") ------------------

  test "tags acceptent une chaîne JSON legacy sans être charcutés" do
    importer.run([ idea_row(id: 3, tags: '["Idée", "Stage"]') ])
    note = LegacyRef.for("academy_idea_notes", 3).new_record
    assert_equal [ "Idée", "Stage" ], note.tags
  end

  # --- Idempotence -----------------------------------------------------------

  test "rejeu = zéro doublon" do
    importer.run([ idea_row ])
    assert_no_difference -> { IdeaNote.count } do
      report = importer.run([ idea_row ])
      assert_equal 0, report.created
      assert_equal 1, report.unchanged
    end
  end

  # --- Fusion par titre (prod vivante fait foi) ------------------------------

  test "un titre déjà présent dans le hub enrichit au lieu de créer" do
    existing = IdeaNote.create!(hub: @hub, title: "Idée existante", content: "", category: "")
    assert_no_difference -> { IdeaNote.count } do
      report = importer.run([ idea_row(id: 9, title: "idée existante", content: "Enrichi", category: "subject") ])
      assert_equal 1, report.enriched
    end
    assert_equal "Enrichi", existing.reload.content
    assert_equal existing, LegacyRef.for("academy_idea_notes", 9).new_record
  end

  test "l'enrichissement n'écrase jamais un champ déjà rempli" do
    IdeaNote.create!(hub: @hub, title: "Déjà là", content: "Original", category: "subject")
    importer.run([ idea_row(id: 10, title: "Déjà là", content: "Écrasé") ])
    assert_equal "Original", IdeaNote.find_by(title: "Déjà là").content
  end

  # --- Fidélité temporelle ---------------------------------------------------

  test "timestamps legacy préservés à la création" do
    created = Time.zone.parse("2024-02-26 12:06:09")
    importer.run([ idea_row(id: 11, created_at: created) ])
    assert_equal created, LegacyRef.for("academy_idea_notes", 11).new_record.created_at
  end

  # --- Skip-and-log (titre requis) -------------------------------------------

  test "une idée sans titre est skippée et journalisée, jamais bloquante" do
    report = nil
    assert_difference -> { IdeaNote.count } => 1 do
      report = importer.run([ idea_row(id: 12, title: ""), idea_row(id: 13, title: "OK") ])
    end
    assert_equal 1, report.skipped
    assert_equal 1, report.created
    assert_equal 12, report.errors.first[:id]
  end
end
