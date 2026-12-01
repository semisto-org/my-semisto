# 2026-11-04 — Food Forest Heroes, étape 9 : reprendre les réponses du
# formulaire Tally du Welcome Day dans « Mon positionnement ».
#
#   bin/rails heroes:import_tally                       # aperçu, rien n'est écrit
#   CONFIRM=oui-importer bin/rails heroes:import_tally  # écrit
#
# Les réponses viennent de l'API Tally (TALLY_API_KEY) ou d'un fichier JSON
# (FILE=…, la liste `submissions` de l'API). Seuls les positionnements vides
# sont remplis.
namespace :heroes do
  desc "Reprend les réponses Tally du Welcome Day dans « Mon positionnement »"
  task import_tally: :environment do
    submissions = if ENV["FILE"].present?
      data = JSON.parse(File.read(ENV.fetch("FILE")))
      data.is_a?(Hash) ? Array(data["submissions"]) : data
    elsif ENV["TALLY_API_KEY"].present?
      HeroProfileImport.fetch(ENV.fetch("TALLY_API_KEY"), form_id: ENV.fetch("FORM_ID", HeroProfileImport::FORM_ID))
    else
      abort "Pose TALLY_API_KEY=… ou FILE=chemin.json"
    end
    write = ENV["CONFIRM"] == "oui-importer"
    result = HeroProfileImport.new(submissions).run!(dry_run: !write)
    puts "#{submissions.size} réponses : #{result.imported} #{write ? "reprises" : "à reprendre"}, " \
         "#{result.skipped_filled} déjà remplies (gardées), #{result.unknown_email} sans membre à cette adresse."
    puts "Aperçu seulement : CONFIRM=oui-importer pour écrire." unless write
  end
end
