# #1250 — CE QUE LA BASE DE DÉV A DE PLUS, ET DE MOINS, QUE `db/schema.rb`.
#
# Lecture seule. Appelé par `bin/base-dev-reparer`, ou seul :
#
#   bin/rails runner -e development script/base_dev_etat.rb
#
# C'est la mesure qui a ouvert #1250, rendue rejouable : le 2026-09-16 elle
# aurait dit « 3 colonnes + 1 index manquants sur schedule_entries, 1 colonne en
# trop sur timesheets ». On réutilise l'analyseur de `lib/garde_schema.rb` pour
# lire le fichier, et l'introspection PostgreSQL pour lire la base.

connexion = ActiveRecord::Base.connection
nom_base = connexion.current_database
attendu = GardeSchema.objets(Rails.root.join("db/schema.rb").read)

SYSTEME = %w[schema_migrations ar_internal_metadata].freeze

reel = {}
tables = connexion.tables - SYSTEME
tables.each do |table|
  ajout = ->(objet) { reel[objet.cle] = objet }
  ajout.call(GardeSchema::Objet.new(sorte: :table, table: table, nom: table))

  cle_primaire = Array(connexion.primary_key(table))
  connexion.columns(table).each do |colonne|
    # La clé primaire implicite n'est pas listée par `create_table` : on ne la
    # compte des deux côtés que si le schéma la déclare (tables `id: false`).
    next if cle_primaire.include?(colonne.name) && !attendu.key?("colonne/#{table}/#{colonne.name}")

    ajout.call(GardeSchema::Objet.new(sorte: :colonne, table: table, nom: colonne.name))
  end

  connexion.indexes(table).each do |index|
    ajout.call(GardeSchema::Objet.new(sorte: :index, table: table, nom: index.name, colonnes: Array(index.columns)))
  end
end

manquants = (attendu.keys - reel.keys).map { |cle| attendu[cle] }
en_trop = (reel.keys - attendu.keys).map { |cle| reel[cle] }
version_base = connexion.select_value("select max(version) from schema_migrations").to_s
version_fichier = Rails.root.join("db/schema.rb").read[/define\(version: ([0-9_]+)\)/, 1].to_s.delete("_")

puts "base                      : #{nom_base}"
puts "tables                    : #{tables.size}"
puts "dernière migration en base: #{version_base}"
puts "db/schema.rb versionné    : #{version_fichier}"
puts

if manquants.empty? && en_trop.empty?
  puts "✅ la base déclare exactement les objets de db/schema.rb."
else
  puts "❌ #{manquants.size} objet(s) MANQUANT(S) — db/schema.rb les déclare, la base ne les a pas."
  puts "   Un dump depuis cette base les SUPPRIMERAIT du fichier versionné."
  manquants.sort_by(&:cle).each { |o| puts "   · #{o}" }
  puts
  puts "❌ #{en_trop.size} objet(s) EN TROP — la base les a, db/schema.rb ne les déclare pas."
  puts "   Ils viennent de branches non mergées ; un dump les ferait voyager."
  en_trop.sort_by(&:cle).each { |o| puts "   · #{o}" }
  puts
  puts "Réparation : CONFIRM=oui-reconstruire bin/base-dev-reparer"
end

exit(manquants.empty? && en_trop.empty? ? 0 : 1)
