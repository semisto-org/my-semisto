# #1176 (ISC-1100 → ISC-1102) — uniformiser les fiches contacts : prénom / nom
# remis à l'endroit, casse normalisée.
#
#   bin/rails contacts:noms:uniformiser                      # SIMULATION — n'écrit rien
#   bin/rails contacts:noms:uniformiser HUB=semisto          # un seul hub
#   CONFIRM=oui-corriger bin/rails contacts:noms:uniformiser # écrit
#
# La simulation est le défaut, et c'est le point : la passe touche des fiches
# que Michael a saisies à la main. On relit le rapport ligne à ligne (« ancien →
# nouveau », plus la règle qui a conclu), on relit la liste des ambiguës — qui
# est le travail manuel restant — et SEULEMENT ensuite on confirme.
namespace :contacts do
  namespace :noms do
    desc "Uniformise prénom/nom des contacts (simulation ; CONFIRM=oui-corriger pour écrire)"
    task uniformiser: :environment do
      hubs = ENV["HUB"].present? ? Hub.where(slug: ENV["HUB"]) : Hub.all
      abort("Aucun hub ne correspond à HUB=#{ENV['HUB']}") if hubs.none?

      ecrire = ENV["CONFIRM"] == "oui-corriger"
      passe  = ContactNamesUniformisation.new(hubs: hubs)
      lignes = ecrire ? passe.perform! : passe.lignes

      puts "[contacts:noms] #{ecrire ? 'ÉCRITURE' : 'SIMULATION (rien n’est écrit)'} — hubs : #{hubs.map(&:slug).join(', ')}"
      puts
      puts ContactNamesUniformisation.to_text(lignes)
      puts
      puts "Fiches ambiguës — à corriger à la main dans Contacto :"
      puts ContactNamesUniformisation.ambigues_to_text(lignes)
      puts
      puts "→ relire le rapport, puis : CONFIRM=oui-corriger bin/rails contacts:noms:uniformiser" unless ecrire
    end
  end
end
