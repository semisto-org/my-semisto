# 2026-11-16: ranger les rappels d'événements déjà reçus (voir EventReminders).
#
#   bin/rails notifications:collapse_event_reminders                         # lecture seule
#   CONFIRM=oui-nettoyer bin/rails notifications:collapse_event_reminders    # nettoie
#
# Deux gestes : par (personne, événement), seul le rappel le plus récent reste ;
# puis les rappels d'événements terminés passent en lu.
namespace :notifications do
  desc "Rappels d'événements : un seul par personne et par événement, ceux du passé en lu (CONFIRM=oui-nettoyer)"
  task collapse_event_reminders: :environment do
    clean = ENV["CONFIRM"] == "oui-nettoyer"
    puts(clean ? "[rappels] NETTOYAGE" : "[rappels] lecture seule (CONFIRM=oui-nettoyer pour nettoyer)")

    duplicates = EventReminders.duplicates.count
    past = EventReminders.past.count
    puts "[rappels] #{duplicates} rappels en double (le plus récent est gardé)"
    puts "[rappels] #{past} rappels non lus d'événements terminés"
    next unless clean

    deleted = EventReminders.collapse_duplicates!
    read = EventReminders.expire_past!
    puts "[rappels] #{deleted} doublons supprimés, #{read} rappels passés marqués lus"
  end
end
