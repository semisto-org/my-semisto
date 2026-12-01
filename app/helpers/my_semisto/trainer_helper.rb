module MySemisto
  # 2026-10-28 — l'Espace formateur : dates et lieux d'une activité, lus sur ses
  # séances (`ScheduleEntry`) avec repli sur la fiche de l'activité.
  module TrainerHelper
    # « 3 – 5 juin 2027 » depuis les séances, sinon les dates de l'activité.
    def trainer_activity_dates(activity, entries)
      days = entries.filter_map { |e| e.starts_at&.to_date }
      ends = entries.filter_map { |e| (e.ends_at || e.starts_at)&.to_date }
      first = days.min || activity.starts_on
      last = ends.max || activity.ends_on
      return t("my_semisto.trainer.dates_undefined") if first.nil? && last.nil?

      my_semisto_date_range(first, last)
    end

    # Les lieux distincts : celui de l'activité (`TrainingLocation`), puis ceux
    # que portent les séances (`location`), sans doublon.
    def trainer_activity_places(activity, entries)
      [
        activity.training_location&.then { |l| [ l.name, l.address.presence ].compact.join(", ") },
        *entries.reject(&:cancelled?).map { |e| e.location.presence }
      ].compact.map(&:strip).uniq { |p| p.downcase }
    end

    def trainer_entry_line(entry)
      return t("my_semisto.trainer.dates_undefined") if entry.starts_at.nil?

      date = l(entry.starts_at.to_date, format: "%A %-d %B %Y").capitalize
      return date if entry.all_day

      hours = [ my_semisto_time(entry.starts_at), (my_semisto_time(entry.ends_at) if entry.ends_at) ].compact.join(" – ")
      "#{date}, #{hours}"
    end
  end
end
