# Import des spécimens réellement plantés, depuis l'export JSON de l'ancienne app.
#
#   bin/rails "plant:specimens:import[/chemin/legacy_specimens.json]"
#
# La mécanique vit dans `Plant::SpecimenImport` — la tâche ne fait que lire le
# fichier et rendre compte.
namespace :plant do
  namespace :specimens do
    desc "Importe les spécimens plantés depuis un export JSON de l'ancienne app"
    task :import, [ :path ] => :environment do |_task, args|
      path = args[:path] or abort('Chemin du JSON requis : bin/rails "plant:specimens:import[/chemin/fichier.json]"')
      rows = JSON.parse(File.read(path))
      puts "#{rows.size} lignes à traiter"

      result = ::Plant::SpecimenImport.call(rows)

      puts "#{result.imported} spécimens importés ou mis à jour · #{::Plant::Specimen.count} en base"
      puts "#{::Plant::Species.where(id: ::Plant::Specimen.select(:species_id)).count} espèces désormais documentées par le terrain"
      next if result.unmatched.empty?

      puts "NON RATTACHÉS (#{result.unmatched_rows} lignes, #{result.unmatched.size} noms) :"
      result.unmatched.sort_by { |_name, n| -n }.first(20).each { |name, n| puts "  #{name} × #{n}" }
    end
  end
end
