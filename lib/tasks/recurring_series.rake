# 2026-11-02 — l'état des séries récurrentes du calendrier, série par série.
#
#   bin/rails schedule:recurring_audit                        # lecture seule
#   CONFIRM=oui-reparer bin/rails schedule:recurring_audit    # répare
#
# Deux défauts possibles, tous deux corrigés dans le code le même jour :
#   · DOUBLONS : deux occurrences actives à la même date d'une même série ;
#   · AVENIR VIDÉ : « modifier toute la série » jetait les occurrences à venir
#     sans pouvoir les reposer (elles restaient attachées, en corbeille, et
#     bloquaient leur date). On les reconnaît à leur geste : plusieurs
#     occurrences futures jetées dans la MÊME seconde. Une occurrence supprimée
#     seule (« cet événement ») part seule et n'est jamais touchée.
#
# La réparation détache les occurrences jetées en bloc (elles restent dans la
# corbeille) puis redéroule la série. Les doublons ne sont que signalés : lequel
# garder (commentaires, compte rendu, lien Meet) est une décision humaine.
namespace :schedule do
  desc "Séries récurrentes : doublons d'occurrences et avenir vidé (CONFIRM=oui-reparer pour réparer)"
  task recurring_audit: :environment do
    repair = ENV["CONFIRM"] == "oui-reparer"
    puts(repair ? "[séries] RÉPARATION" : "[séries] lecture seule (CONFIRM=oui-reparer pour réparer)")

    ScheduleEntry.series_parents.joins(:recording).merge(Recording.active).includes(:recording).find_each do |series|
      instances = series.series_instances.includes(:recording).select(&:recording)
      active = instances.select { |i| i.recording.status == "active" }
      title = "##{series.recording.id} « #{series.recording.title} »"

      active.group_by { |i| i.starts_at&.to_date }.each do |date, batch|
        next if batch.size < 2
        puts "#{title} DOUBLON le #{date} : recordings #{batch.map { |i| i.recording.id }.join(', ')}"
      end

      discarded_in_block = instances.select { |i| i.recording.status == "trashed" && i.starts_at && i.starts_at >= Time.current }
                                .group_by { |i| i.recording.trashed_at&.change(usec: 0) }
                                .select { |at, batch| at && batch.size >= 2 }
                                .values.flatten
      next if discarded_in_block.empty?

      puts "#{title} AVENIR VIDÉ : #{discarded_in_block.size} occurrences jetées en bloc"
      next unless repair

      discarded_in_block.each { |i| i.detach_from_series!(remember: false) }
      rested = RecurrenceExpander.expand!(series)
      puts "#{title} réparé : #{rested.size} occurrences reposées"
    end
  end
end
