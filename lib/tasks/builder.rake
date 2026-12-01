# ISC-1145 (#1182) — LA COMMANDE D'IMPORT DE L'HISTORIQUE TALLY.
#
# En production, dans le conteneur Coolify :
#
#   bin/rails builder:import_tally
#
# Attendu au premier passage : 22 créées, 0 sautée (les trois auteurs existent
# avec ces `user_id`). Au second : 0 créée, 22 déjà importées — la tâche est
# idempotente par construction, et l'index unique partiel sur
# `tally_submission_id` (B1) le tient même si deux passages se croisent.
#
# La tâche est une COQUILLE : toute la logique vit dans `BuilderTallyImport`,
# qui se teste sans Rake et se rejoue depuis une console si besoin. Une tâche
# rake qui contient sa propre logique est une logique qu'on ne peut vérifier
# qu'en la lançant.
namespace :builder do
  desc "Importe l'historique des retours Tally dans le Terranova Builder (idempotent)"
  task :import_tally, [ :path ] => :environment do |_tache, arguments|
    rapport = BuilderTallyImport.new(path: arguments[:path]).call
    rapport.lignes.each { |ligne| puts ligne }
  end
end
