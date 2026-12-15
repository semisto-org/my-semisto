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
class GardeSchemaTest < ActiveSupport::TestCase
  COLONNES_GOOGLE = %w[google_event_id google_sync_error google_sync_failed_at].freeze
  INDEX_GOOGLE = "index_schedule_entries_on_google_event_id".freeze

  setup do
    @schema_main = Rails.root.join("db/schema.rb").read
  end

  # ── Le scénario du 2026-09-16 ─────────────────────────────────────────────

  test "un dump depuis la base partagée perd les quatre objets google_* et la garde les nomme" do
    dump = dump_depuis_la_base_divergente(@schema_main)

    perdus = GardeSchema.inexpliques(avant: @schema_main, apres: dump, migrations: "")

    assert_equal 4, perdus.size, "attendu 4 objets perdus, obtenu :\n#{perdus.map(&:to_s).join("\n")}"
    assert_equal COLONNES_GOOGLE.sort,
                 perdus.select { |o| o.sorte == :colonne }.map(&:nom).sort
    assert_equal [ INDEX_GOOGLE ], perdus.select { |o| o.sorte == :index }.map(&:nom)
    assert perdus.all? { |o| o.table == "schedule_entries" }

    message = GardeSchema.message(perdus, ref_base: "abc123def456")
    (COLONNES_GOOGLE + [ INDEX_GOOGLE ]).each do |objet|
      assert_includes message, objet, "le message doit NOMMER #{objet}"
    end
  end

  test "la colonne en vol d'une autre branche n'est pas une régression — elle est seulement ajoutée" do
    # `beyond_package` APPARAÎT dans le dump : c'est l'autre moitié du défaut,
    # et ce n'est pas à cette garde-ci de l'attraper (c'est #775). Elle ne doit
    # surtout pas la compter comme une perte.
    dump = dump_depuis_la_base_divergente(@schema_main)

    assert_includes dump, "beyond_package", "le décor doit bien porter la colonne en vol"
    perdus = GardeSchema.inexpliques(avant: @schema_main, apres: dump, migrations: "")
    assert_empty perdus.select { |o| o.nom == "beyond_package" }
  end

  # ── Le vert : une suppression que la branche assume ───────────────────────

  test "une suppression portée par une migration de la branche passe" do
    dump = sans_colonnes_google(@schema_main)
    migration = <<~RUBY
      class RemoveGoogleSyncFromScheduleEntries < ActiveRecord::Migration[8.1]
        def change
          remove_column :schedule_entries, :google_event_id, :string
          remove_column :schedule_entries, :google_sync_error, :string
          remove_column :schedule_entries, :google_sync_failed_at, :datetime
        end
      end
    RUBY

    perdus = GardeSchema.inexpliques(avant: @schema_main, apres: dump, migrations: migration)

    assert_empty perdus.map(&:to_s),
                 "l'index tombe AVEC sa colonne : aucune migration ne le nomme jamais"
  end

  test "une table supprimée par une migration emporte ses colonnes et ses index" do
    dump = @schema_main.sub(/^  create_table "active_storage_variant_records".*?^  end\n/m, "")
    assert_not_includes dump, %(create_table "active_storage_variant_records")

    portee = "drop_table :active_storage_variant_records"
    assert_empty GardeSchema.inexpliques(avant: @schema_main, apres: dump, migrations: portee)
    assert_not_empty GardeSchema.inexpliques(avant: @schema_main, apres: dump, migrations: "")
  end

  test "une migration qui parle d'une AUTRE colonne de la table n'explique rien" do
    dump = sans_colonnes_google(@schema_main)
    migration = "add_column :schedule_entries, :meeting_room, :string"

    perdus = GardeSchema.inexpliques(avant: @schema_main, apres: dump, migrations: migration)

    assert_equal 4, perdus.size
  end

  test "un préfixe de nom ne vaut pas mention" do
    # `google_event_id_backup` ne dit rien de `google_event_id` : la frontière
    # de mot doit tenir sur les underscores, que `\\b` ne voit pas.
    assert GardeSchema.mentionne?("remove_column :x, :google_event_id", "google_event_id")
    assert_not GardeSchema.mentionne?("add_column :x, :google_event_id_backup", "google_event_id")
    assert_not GardeSchema.mentionne?("add_column :x, :ex_google_event_id", "google_event_id")
  end

  # ── L'analyseur ───────────────────────────────────────────────────────────

  test "le schéma du dépôt se lit entièrement" do
    objets = GardeSchema.objets(@schema_main)

    tables = objets.values.select { |o| o.sorte == :table }
    colonnes = objets.values.select { |o| o.sorte == :colonne }
    index = objets.values.select { |o| o.sorte == :index }

    assert_equal @schema_main.scan(/^  create_table "/).size, tables.size
    assert_equal @schema_main.scan(/^    t\.index \[/).size, index.size
    assert_operator colonnes.size, :>, 1_000, "le schéma est illisible — la garde mesurerait le vide"

    google = objets.values.select { |o| o.table == "schedule_entries" && o.nom.include?("google") }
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

    objets = GardeSchema.objets(source)

    assert_equal %w[colonne index table].sort, objets.values.map { |o| o.sorte.to_s }.sort
    assert_equal [ "hub_id" ], objets.values.select { |o| o.sorte == :index }.first.colonnes
  end

  # ── L'accès à git, sur le dépôt réel ──────────────────────────────────────

  test "le point de base se résout et le schéma s'y relit" do
    base = GardeSchema.point_de_base(Rails.root.to_s)
    skip "aucune branche de base lisible" if base.nil?

    assert_match(/\A[0-9a-f]{40}\z/, base)
    assert_includes GardeSchema.schema_de(Rails.root.to_s, base).to_s, "ActiveRecord::Schema"
  end

  test "une référence de base illisible rend un verdict nul plutôt qu'un faux verdict" do
    with_env("TN_SCHEMA_REF_BASE" => "refs/heads/n-existe-pas-#{SecureRandom.hex(4)}") do
      assert_nil GardeSchema.verdict(racine: Rails.root.to_s)
    end
  end

  private

  # Ce qu'un `bin/rails db:migrate` aurait dumpé depuis la base mesurée le
  # 2026-09-16 : les colonnes `google_*` et leur index en moins, la colonne
  # `beyond_package` d'une branche non mergée en plus.
  def dump_depuis_la_base_divergente(schema)
    avec_colonne_en_vol(sans_colonnes_google(schema))
  end

  def sans_colonnes_google(schema)
    lignes = schema.lines.reject do |ligne|
      COLONNES_GOOGLE.any? { |c| ligne.include?(%("#{c}")) } && ligne.match?(/^    t\./)
    end
    assert_equal schema.lines.size - 4, lignes.size, "le décor doit retirer exactement 4 lignes"
    lignes.join
  end

  def avec_colonne_en_vol(schema)
    schema.sub(/^(  create_table "timesheets".*?\n)/m) do
      "#{Regexp.last_match(1)}    t.boolean \"beyond_package\", default: false, null: false\n"
    end
  end

  def with_env(valeurs)
    anciennes = valeurs.keys.to_h { |cle| [ cle, ENV[cle] ] }
    valeurs.each { |cle, valeur| ENV[cle] = valeur }
    yield
  ensure
    anciennes.each { |cle, valeur| ENV[cle] = valeur }
  end
end
