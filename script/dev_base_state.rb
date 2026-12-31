# #1250 — CE QUE LA BASE DE DÉV A DE PLUS, ET DE MOINS, QUE `db/schema.rb`.
#
# Lecture seule. Appelé par `bin/base-dev-reparer`, ou seul :
#
#   bin/rails runner -e development script/dev_base_state.rb
#
# C'est la mesure qui a ouvert #1250, rendue rejouable : le 2026-09-16 elle
# aurait dit « 3 colonnes + 1 index manquants sur schedule_entries, 1 colonne en
# trop sur timesheets ». On réutilise l'analyseur de `lib/schema_guard.rb` pour
# lire le fichier, et l'introspection PostgreSQL pour lire la base.

connection = ActiveRecord::Base.connection
base_name = connection.current_database
expected = SchemaGuard.objects(Rails.root.join("db/schema.rb").read)

SYSTEM_TABLES = %w[schema_migrations ar_internal_metadata].freeze

actual = {}
tables = connection.tables - SYSTEM_TABLES
tables.each do |table|
  addition = ->(object) { actual[object.key] = object }
  addition.call(SchemaGuard::ObjectItem.new(kind: :table, table: table, name: table))

  primary_key = Array(connection.primary_key(table))
  connection.columns(table).each do |column|
    # La clé primaire implicite n'est pas listée par `create_table` : on ne la
    # compte des deux côtés que si le schéma la déclare (tables `id: false`).
    next if primary_key.include?(column.name) && !expected.key?("column/#{table}/#{column.name}")

    addition.call(SchemaGuard::ObjectItem.new(kind: :column, table: table, name: column.name))
  end

  connection.indexes(table).each do |index|
    addition.call(SchemaGuard::ObjectItem.new(kind: :index, table: table, name: index.name, columns: Array(index.columns)))
  end
end

missing = (expected.keys - actual.keys).map { |key| expected[key] }
extra = (actual.keys - expected.keys).map { |key| actual[key] }
version_base = connection.select_value("select max(version) from schema_migrations").to_s
version_file = Rails.root.join("db/schema.rb").read[/define\(version: ([0-9_]+)\)/, 1].to_s.delete("_")

puts "base                      : #{base_name}"
puts "tables                    : #{tables.size}"
puts "dernière migration en base: #{version_base}"
puts "db/schema.rb versionné    : #{version_file}"
puts

if missing.empty? && extra.empty?
  puts "✅ la base déclare exactement les objets de db/schema.rb."
else
  puts "❌ #{missing.size} objet(s) MANQUANT(S) — db/schema.rb les déclare, la base ne les a pas."
  puts "   Un dump depuis cette base les SUPPRIMERAIT du fichier versionné."
  missing.sort_by(&:key).each { |o| puts "   · #{o}" }
  puts
  puts "❌ #{extra.size} objet(s) EN TROP — la base les a, db/schema.rb ne les déclare pas."
  puts "   Ils viennent de branches non mergées ; un dump les ferait voyager."
  extra.sort_by(&:key).each { |o| puts "   · #{o}" }
  puts
  puts "Réparation : CONFIRM=oui-reconstruire bin/base-dev-reparer"
end

exit(missing.empty? && extra.empty? ? 0 : 1)
