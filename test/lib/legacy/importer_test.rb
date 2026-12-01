require "test_helper"

class LegacyImporterTest < ActiveSupport::TestCase
  # Importeur-sonde : démontre unresolved! (FK vers un domaine non importé).
  class RefImporter < Legacy::Importer
    def legacy_table = "widgets"
    def target_class = User

    private

    def attributes(row)
      if row[:owner_id]
        unresolved!(row, fk_column: "owner_id", target_table: "members", target_legacy_id: row[:owner_id])
      end
      { email_address: row[:email], name: row[:name] }.compact
    end

    def create_only_attributes(_row) = { password: "s3cret-pass" }
  end

  # Importeur-sonde : résout une FK vers un User d'un domaine déjà importé.
  class OwnedImporter < Legacy::Importer
    attr_reader :resolved

    def legacy_table = "things"
    def target_class = User

    private

    def attributes(row)
      @resolved = resolve!(row, fk_column: "user_id", legacy_table: "users", legacy_id: row[:user_id])
      { email_address: row[:email] }.compact
    end

    def create_only_attributes(_row) = { password: "s3cret-pass" }
  end

  # --- Idempotence / création (ISC-226) -------------------------------------

  test "importing new rows creates records and LegacyRefs" do
    rows = [
      { id: 101, email: "alice@example.com", name: "Alice", locale: "fr" },
      { id: 102, email: "bob@example.com", name: "Bob", locale: "en" }
    ]
    report = nil
    assert_difference -> { User.count } => 2, -> { LegacyRef.count } => 2 do
      report = Legacy::UserImporter.new.run(rows)
    end
    assert_equal 2, report.created
    assert_equal User.find_by(email_address: "alice@example.com"),
                 LegacyRef.for("users", 101).new_record
  end

  test "replaying the same import produces zero duplicates" do
    rows = [ { id: 101, email: "alice@example.com", name: "Alice" } ]
    Legacy::UserImporter.new.run(rows)

    assert_no_difference -> { User.count } do
      report = Legacy::UserImporter.new.run(rows)
      assert_equal 0, report.created
      assert_equal 1, report.unchanged
    end
  end

  # --- Fusion par email (ISC-226 / ISA 2026-07-02 c) ------------------------

  test "a row matching an existing email enriches instead of creating" do
    existing = users(:one) # one@example.com, name nil (fixture)
    rows = [ { id: 200, email: existing.email_address, name: "Michael" } ]

    assert_no_difference -> { User.count } do
      report = Legacy::UserImporter.new.run(rows)
      assert_equal 1, report.enriched
    end
    assert_equal "Michael", existing.reload.full_name
    assert_equal existing, LegacyRef.for("users", 200).new_record
  end

  test "enrichment never overwrites a field already set in the live prod" do
    existing = users(:one)
    existing.update!(full_name: "Original")
    rows = [ { id: 201, email: existing.email_address, name: "Écrasé" } ]

    Legacy::UserImporter.new.run(rows)
    assert_equal "Original", existing.reload.full_name # champ non vide → intouché
  end

  # --- Rapport de run --------------------------------------------------------

  test "the run report tallies created / enriched / unchanged / unresolved / skipped" do
    report = Legacy::UserImporter.new.run([ { id: 101, email: "alice@example.com" } ])
    assert_equal({ table: "users", created: 1, enriched: 0, unchanged: 0, unresolved: 0, skipped: 0, errors: [] }, report.to_h)
  end

  # --- Fidélité temporelle (plan §3bis M2) -----------------------------------

  test "legacy timestamps are preserved at creation" do
    created = Time.zone.parse("2021-03-14 09:26:53")
    updated = Time.zone.parse("2024-11-02 18:00:00")
    Legacy::UserImporter.new.run([ { id: 500, email: "old@example.com", created_at: created, updated_at: updated } ])

    user = User.find_by(email_address: "old@example.com")
    assert_equal created, user.created_at
    assert_equal updated, user.updated_at
  end

  # --- Skip-and-log (plan §3bis M6/m4) ---------------------------------------

  test "an invalid row is skipped and journaled without halting the run" do
    rows = [
      { id: 400, email: "", name: "Sans email" },          # invalide (email requis)
      { id: 401, email: "apres@example.com", name: "OK" }  # doit passer malgré la ligne précédente
    ]
    report = nil
    assert_difference -> { User.count } => 1 do
      report = Legacy::UserImporter.new.run(rows)
    end
    assert_equal 1, report.skipped
    assert_equal 1, report.created
    assert_equal 400, report.errors.first[:id]
    assert_match(/RecordInvalid/, report.errors.first[:error])
    assert User.exists?(email_address: "apres@example.com")
  end

  # --- Refs non résolues (ISC-227) ------------------------------------------

  test "an unresolvable FK is stored, not silently lost" do
    rows = [ { id: 1, email: "widget@example.com", owner_id: 99 } ]
    assert_difference -> { LegacyUnresolvedRef.count } => 1 do
      report = RefImporter.new.run(rows)
      assert_equal 1, report.unresolved
    end
    ref = LegacyUnresolvedRef.last
    assert_equal %w[widgets 1 owner_id members 99],
                 [ ref.from_table, ref.from_legacy_id, ref.fk_column, ref.target_table, ref.target_legacy_id ]
  end

  test "re-logging the same unresolved FK is idempotent" do
    rows = [ { id: 1, email: "widget@example.com", owner_id: 99 } ]
    RefImporter.new.run(rows)
    assert_no_difference -> { LegacyUnresolvedRef.count } do
      RefImporter.new.run(rows) # rejeu : LegacyRef existe → enrich, unresolved! re-loggé sans doublon
    end
  end

  # --- Résolution FK cross-domaine (cœur du pattern étrangleur) --------------

  test "an importer resolves a FK to an already-imported record via LegacyRef" do
    Legacy::UserImporter.new.run([ { id: 300, email: "owner@example.com", name: "Owner" } ])
    importer = OwnedImporter.new
    assert_no_difference -> { LegacyUnresolvedRef.count } do
      importer.run([ { id: 1, email: "thing@example.com", user_id: 300 } ])
    end
    assert_equal User.find_by(email_address: "owner@example.com"), importer.resolved
    assert_equal 0, importer.report.unresolved
  end

  test "a FK to a not-yet-imported domain resolves to nil and is logged" do
    importer = OwnedImporter.new
    assert_difference -> { LegacyUnresolvedRef.count } => 1 do
      importer.run([ { id: 1, email: "thing@example.com", user_id: 999 } ])
    end
    assert_nil importer.resolved
    assert_equal 1, importer.report.unresolved
  end

  test "a legacy row with a blank email is journaled, never merged silently" do
    report = Legacy::UserImporter.new.run([ { id: 410, email: "", name: "X" } ])
    assert_equal 1, report.skipped
    assert_equal 0, report.created + report.enriched + report.unchanged
    assert_nil LegacyRef.for("users", 410)
  end

  # --- LegacyRef modèle ------------------------------------------------------

  test "LegacyRef enforces uniqueness per (legacy_table, legacy_id)" do
    LegacyRef.link!("users", 5, users(:one))
    dup = LegacyRef.new(legacy_table: "users", legacy_id: "5", new_record: users(:two))
    assert_not dup.valid?
  end
end
