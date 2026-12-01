# #1082 — répondre en trente secondes à « pourquoi la transcription a échoué ».
#
# Le 2026-09-03, la réponse a demandé un SSH, un `docker exec`, et une demi-heure
# pour découvrir qu'un `libwhisper.so.1` manquait. Le rapport est maintenant à
# une commande, dans le conteneur comme en local :
#
#   bin/rails transcription:diagnostic
#
# Aucune base n'est touchée : ce sont sept sondes de système de fichiers et
# trois lancements à vide.
namespace :transcription do
  desc "État des sept éléments de la chaîne : présent / démarre / pourquoi pas"
  task diagnostic: :environment do
    puts Transcription::Chain.diagnostic
    puts
    manquants = Transcription::Chain.missing
    if manquants.empty?
      puts "CHAÎNE DISPONIBLE — une réunion déposée sera transcrite."
    else
      puts "CHAÎNE INDISPONIBLE — #{manquants.size} élément(s) :"
      manquants.each { |m| puts "  • #{m}" }
    end
  end
end
