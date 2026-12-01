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
    reparer = ENV["CONFIRM"] == "oui-reparer"
    puts(reparer ? "[séries] RÉPARATION" : "[séries] lecture seule (CONFIRM=oui-reparer pour réparer)")

    ScheduleEntry.series_parents.joins(:recording).merge(Recording.active).includes(:recording).find_each do |serie|
      instances = serie.series_instances.includes(:recording).select(&:recording)
      actives = instances.select { |i| i.recording.status == "active" }
      titre = "##{serie.recording.id} « #{serie.recording.title} »"

      actives.group_by { |i| i.starts_at&.to_date }.each do |date, lot|
        next if lot.size < 2
        puts "#{titre} DOUBLON le #{date} : recordings #{lot.map { |i| i.recording.id }.join(', ')}"
      end

      jetees_en_bloc = instances.select { |i| i.recording.status == "trashed" && i.starts_at && i.starts_at >= Time.current }
                                .group_by { |i| i.recording.trashed_at&.change(usec: 0) }
                                .select { |at, lot| at && lot.size >= 2 }
                                .values.flatten
      next if jetees_en_bloc.empty?

      puts "#{titre} AVENIR VIDÉ : #{jetees_en_bloc.size} occurrences jetées en bloc"
      next unless reparer

      jetees_en_bloc.each { |i| i.detach_from_series!(remember: false) }
      reposees = RecurrenceExpander.expand!(serie)
      puts "#{titre} réparé : #{reposees.size} occurrences reposées"
    end
  end
end
