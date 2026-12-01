# #651 — rétro-remplissage des références croisées.
#
# Deux raisons de l'écrire, et la seconde compte autant que la première :
#
#   1. RATTRAPAGE. Le système ne synchronisait que `messages#create/update` et
#      la naissance d'un commentaire — et son motif ne reconnaissait que
#      `/messages`, `/documents`, `/recordings`. Tout le reste (tâches, cartes,
#      événements, notes, descriptions de liste) n'a jamais rien enregistré.
#   2. FILET. La synchronisation à l'écriture avale ses erreurs (une référence
#      est un confort de lecture, jamais une raison de faire échouer une
#      écriture). Il faut donc un moyen de reconstruire l'état exact à froid.
#
# Le geste est le MÊME que celui de l'écriture (`sync_references!`, qui
# réconcilie) : rejouable autant de fois qu'on veut, et il retire aussi les
# références devenues fausses.
namespace :references do
  desc "Rejoue la détection des références sur tous les recordings (idempotent). HUB=<id> pour restreindre."
  task backfill: :environment do
    scope = Recording.all
    if (hub_id = ENV["HUB"].presence)
      scope = scope.in_hub(Hub.find(hub_id))
      puts "Hub #{hub_id} uniquement."
    end

    total = scope.count
    avant = RecordingReference.count
    faits = 0
    echecs = 0

    scope.find_each(batch_size: 200) do |recording|
      recording.sync_references!
      faits += 1
      puts "  #{faits}/#{total}…" if (faits % 500).zero?
    rescue StandardError => e
      echecs += 1
      warn "  ÉCHEC recording##{recording.id} (#{recording.recordable_type}) : #{e.class} #{e.message}"
    end

    apres = RecordingReference.count
    puts "Recordings parcourus : #{faits}/#{total} (échecs : #{echecs})"
    puts "Références : #{avant} → #{apres} (delta #{apres - avant})"
  end
end
