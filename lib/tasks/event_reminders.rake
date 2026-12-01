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
    nettoyer = ENV["CONFIRM"] == "oui-nettoyer"
    puts(nettoyer ? "[rappels] NETTOYAGE" : "[rappels] lecture seule (CONFIRM=oui-nettoyer pour nettoyer)")

    doublons = EventReminders.duplicates.count
    passes = EventReminders.past.count
    puts "[rappels] #{doublons} rappels en double (le plus récent est gardé)"
    puts "[rappels] #{passes} rappels non lus d'événements terminés"
    next unless nettoyer

    supprimes = EventReminders.collapse_duplicates!
    lus = EventReminders.expire_past!
    puts "[rappels] #{supprimes} doublons supprimés, #{lus} rappels passés marqués lus"
  end
end
