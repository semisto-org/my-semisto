module Academio
  # LES CONFLITS DE LA SAISON (refonte, étape 6 — 2026-10-16 ; design « Périmètre
  # de Terranova », rubrique Saison : « les congés, les lieux et les
  # formateur·rices y apparaissent pour voir les conflits »).
  #
  # Une séance est en conflit quand elle tombe un jour de congé du hub, ou quand
  # une séance d'une AUTRE session la chevauche dans le même lieu ou avec un·e
  # même formateur·rice. Deux séances de la même session ne se gênent jamais :
  # c'est la même équipe, au même endroit, qui l'a voulu.
  #
  # Le chevauchement se lit à l'heure près ; une séance « toute la journée »
  # occupe ses jours entiers. Rien n'est stocké : la liste, le calendrier et la
  # frise relisent la même règle ici.
  class SeasonConflicts
    Conflict = Data.define(:kind, :detail)

    # recordings : Recordings de ScheduleEntry, `recordable` et `bucket` chargés.
    # Rend { recording_id => [Conflict] } — seules les séances en conflit y sont.
    def self.for(recordings, hub:, holidays: nil)
      new(recordings, hub:, holidays:).call
    end

    def initialize(recordings, hub:, holidays:)
      @recordings = recordings
      @hub = hub
      @holidays = holidays
    end

    def call
      conflicts = Hash.new { |h, k| h[k] = [] }
      return {} if @recordings.empty?

      holiday_dates = (@holidays || @hub.training_holidays.where(date: span).to_a).index_by(&:date)
      @recordings.each do |rec|
        days(rec).each do |day|
          next unless (holiday = holiday_dates[day])

          conflicts[rec.id] << Conflict.new(:holiday, holiday.label.presence || I18n.l(day, format: :short_day))
          break
        end
      end

      names = facilitator_names
      by_day = Hash.new { |h, k| h[k] = [] }
      @recordings.each { |rec| days(rec).each { |day| by_day[day] << rec } }
      seen = Set.new
      by_day.each_value do |recs|
        recs.combination(2).each do |a, b|
          next if a.bucket_id == b.bucket_id || !seen.add?([ a.id, b.id ].sort) || !overlap?(a, b)

          if (lieu = location_key(a)) && lieu == location_key(b)
            conflicts[a.id] << Conflict.new(:location, b.bucket.name)
            conflicts[b.id] << Conflict.new(:location, a.bucket.name)
          end
          (a.bucket.facilitator_ids & b.bucket.facilitator_ids).each do |id|
            conflicts[a.id] << Conflict.new(:facilitator, "#{names[id]} · #{b.bucket.name}")
            conflicts[b.id] << Conflict.new(:facilitator, "#{names[id]} · #{a.bucket.name}")
          end
        end
      end
      conflicts.transform_values(&:uniq).to_h
    end

    private

    def span
      firsts = @recordings.map { |rec| rec.recordable.starts_at.to_date }
      lasts = @recordings.map { |rec| last_day(rec) }
      firsts.min..lasts.max
    end

    def last_day(rec)
      entry = rec.recordable
      (entry.ends_at || entry.starts_at).to_date
    end

    def days(rec) = (rec.recordable.starts_at.to_date..last_day(rec)).to_a

    def interval(rec)
      entry = rec.recordable
      return [ entry.starts_at.beginning_of_day, last_day(rec).end_of_day ] if entry.all_day

      [ entry.starts_at, entry.ends_at.presence || entry.starts_at + 1.hour ]
    end

    def overlap?(a, b)
      a_start, a_end = interval(a)
      b_start, b_end = interval(b)
      a_start < b_end && b_start < a_end
    end

    # Le lieu d'une séance : le sien s'il est écrit (et n'est pas un lien de
    # visio), sinon le lieu de la session.
    def location_key(rec)
      own = rec.recordable.location.to_s.squish
      own = nil if own.blank? || own.match?(%r{\Ahttps?://}i)
      (own || rec.bucket.training_location&.name).to_s.squish.downcase.presence
    end

    def facilitator_names
      ids = @recordings.flat_map { |rec| rec.bucket.facilitator_ids }.uniq
      return {} if ids.empty?

      @hub.contacts.where(id: ids).to_a.to_h { |contact| [ contact.id, contact.display_name ] }
    end
  end
end
