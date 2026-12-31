require "test_helper"

# #1250 — LA GARDE, VUE ROUGE.
#
# Une garde qu'on n'a jamais vue rouge n'est pas une garde. Ce banc rejoue le
# scénario MESURÉ le 2026-09-16 sur `terranova_2026_development` : une base qui
# porte les migrations de deux branches (`beyond_package` sur `timesheets`,
# jamais mergée) et à qui manquent les trois colonnes `google_*` de
# `schedule_entries` plus leur index partiel — ceux-là mêmes que `main` déclare.
#
# Le décor part du VRAI `db/schema.rb` du dépôt et lui applique exactement ce
# qu'un dump depuis cette base aurait produit. Une fixture synthétique
# prouverait que l'analyseur sait lire une fixture ; celle-ci prouve qu'il
# attrape le défaut du jour.
class SchemaGuardTest < ActiveSupport::TestCase
  GOOGLE_COLUMNS = %w[google_event_id google_sync_error google_sync_failed_at].freeze
  INDEX_GOOGLE = "index_schedule_entries_on_google_event_id".freeze

  setup do
    @schema_main = Rails.root.join("db/schema.rb").read
  end

  # ── Le scénario du 2026-09-16 ─────────────────────────────────────────────

  test "un dump depuis la base partagée perd les quatre objets google_* et la garde les nomme" do
    dump = dump_from_diverging_database(@schema_main)

    lost = SchemaGuard.unexplained(avant: @schema_main, apres: dump, migrations: "")

    assert_equal 4, lost.size, "attendu 4 objets perdus, obtenu :\n#{lost.map(&:to_s).join("\n")}"
    assert_equal GOOGLE_COLUMNS.sort,
                 lost.select { |o| o.sorte == :colonne }.map(&:nom).sort
    assert_equal [ INDEX_GOOGLE ], lost.select { |o| o.sorte == :index }.map(&:nom)
    assert lost.all? { |o| o.table == "schedule_entries" }

    message = SchemaGuard.message(lost, ref_base: "abc123def456")
    (GOOGLE_COLUMNS + [ INDEX_GOOGLE ]).each do |object|
      assert_includes message, object, "le message doit NOMMER #{object}"
    end
  end

  test "la colonne en vol d'une autre branche n'est pas une régression — elle est seulement ajoutée" do
    # `beyond_package` APPARAÎT dans le dump : c'est l'autre moitié du défaut,
    # et ce n'est pas à cette garde-ci de l'attraper (c'est #775). Elle ne doit
    # surtout pas la compter comme une perte.
    dump = dump_from_diverging_database(@schema_main)

    assert_includes dump, "beyond_package", "le décor doit bien porter la colonne en vol"
    lost = SchemaGuard.unexplained(avant: @schema_main, apres: dump, migrations: "")
    assert_empty lost.select { |o| o.nom == "beyond_package" }
  end

  # ── Le vert : une suppression que la branche assume ───────────────────────

  test "une suppression portée par une migration de la branche passe" do
    dump = without_google_columns(@schema_main)
    migration = <<~RUBY
      class RemoveGoogleSyncFromScheduleEntries < ActiveRecord::Migration[8.1]
        def change
          remove_column :schedule_entries, :google_event_id, :string
          remove_column :schedule_entries, :google_sync_error, :string
          remove_column :schedule_entries, :google_sync_failed_at, :datetime
        end
      end
    RUBY

    lost = SchemaGuard.unexplained(avant: @schema_main, apres: dump, migrations: migration)

    assert_empty lost.map(&:to_s),
                 "l'index tombe AVEC sa colonne : aucune migration ne le nomme jamais"
  end

  test "une table supprimée par une migration emporte ses colonnes et ses index" do
    dump = @schema_main.sub(/^  create_table "active_storage_variant_records".*?^  end\n/m, "")
    assert_not_includes dump, %(create_table "active_storage_variant_records")

    reach = "drop_table :active_storage_variant_records"
    assert_empty SchemaGuard.unexplained(avant: @schema_main, apres: dump, migrations: reach)
    assert_not_empty SchemaGuard.unexplained(avant: @schema_main, apres: dump, migrations: "")
  end

  test "une migration qui parle d'une AUTRE colonne de la table n'explique rien" do
    dump = without_google_columns(@schema_main)
    migration = "add_column :schedule_entries, :meeting_room, :string"

    lost = SchemaGuard.unexplained(avant: @schema_main, apres: dump, migrations: migration)

    assert_equal 4, lost.size
  end

  test "un préfixe de nom ne vaut pas mention" do
    # `google_event_id_backup` ne dit rien de `google_event_id` : la frontière
    # de mot doit tenir sur les underscores, que `\\b` ne voit pas.
    assert SchemaGuard.mentioned?("remove_column :x, :google_event_id", "google_event_id")
    assert_not SchemaGuard.mentioned?("add_column :x, :google_event_id_backup", "google_event_id")
    assert_not SchemaGuard.mentioned?("add_column :x, :ex_google_event_id", "google_event_id")
  end

  # ── L'analyseur ───────────────────────────────────────────────────────────

  test "le schéma du dépôt se lit entièrement" do
    objects = SchemaGuard.objects(@schema_main)

    tables = objects.values.select { |o| o.sorte == :table }
    columns = objects.values.select { |o| o.sorte == :colonne }
    index = objects.values.select { |o| o.sorte == :index }

    assert_equal @schema_main.scan(/^  create_table "/).size, tables.size
    assert_equal @schema_main.scan(/^    t\.index \[/).size, index.size
    assert_operator columns.size, :>, 1_000, "le schéma est illisible — la garde mesurerait le vide"

    google = objects.values.select { |o| o.table == "schedule_entries" && o.nom.include?("google") }
    assert_equal %w[colonne colonne colonne index], google.map { |o| o.sorte.to_s }.sort,
                 "les 3 colonnes google_* et leur index partiel doivent être vus"
  end

  test "un index et une colonne de même nom ne se confondent pas" do
    source = <<~RUBY
      ActiveRecord::Schema[8.1].define(version: 1) do
        create_table "t", force: :cascade do |t|
          t.string "hub_id"
          t.index ["hub_id"], name: "hub_id"
        end
      end
    RUBY

    objects = SchemaGuard.objects(source)

    assert_equal %w[colonne index table].sort, objects.values.map { |o| o.sorte.to_s }.sort
    assert_equal [ "hub_id" ], objects.values.select { |o| o.sorte == :index }.first.colonnes
  end

  # ── L'accès à git, sur le dépôt réel ──────────────────────────────────────

  test "le point de base se résout et le schéma s'y relit" do
    base = SchemaGuard.base_point(Rails.root.to_s)
    skip "aucune branche de base lisible" if base.nil?

    assert_match(/\A[0-9a-f]{40}\z/, base)
    assert_includes SchemaGuard.schema_of(Rails.root.to_s, base).to_s, "ActiveRecord::Schema"
  end

  test "une référence de base illisible rend un verdict nul plutôt qu'un faux verdict" do
    with_env("TN_SCHEMA_REF_BASE" => "refs/heads/n-existe-pas-#{SecureRandom.hex(4)}") do
      assert_nil SchemaGuard.verdict(racine: Rails.root.to_s)
    end
  end

  private

  # Ce qu'un `bin/rails db:migrate` aurait dumpé depuis la base mesurée le
  # 2026-09-16 : les colonnes `google_*` et leur index en moins, la colonne
  # `beyond_package` d'une branche non mergée en plus.
  def dump_from_diverging_database(schema)
    with_in_flight_column(without_google_columns(schema))
  end

  def without_google_columns(schema)
    rows = schema.lines.reject do |row|
      GOOGLE_COLUMNS.any? { |c| row.include?(%("#{c}")) } && row.match?(/^    t\./)
    end
    assert_equal schema.lines.size - 4, rows.size, "le décor doit retirer exactement 4 lignes"
    rows.join
  end

  def with_in_flight_column(schema)
    schema.sub(/^(  create_table "timesheets".*?\n)/m) do
      "#{Regexp.last_match(1)}    t.boolean \"beyond_package\", default: false, null: false\n"
    end
  end

  def with_env(values)
    former = values.keys.to_h { |key| [ key, ENV[key] ] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    former.each { |key, value| ENV[key] = value }
  end
end
