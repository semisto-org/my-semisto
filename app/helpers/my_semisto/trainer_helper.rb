module MySemisto
  # 2026-10-28 — l'Espace formateur : dates et lieux d'une activité, lus sur ses
  # séances (`ScheduleEntry`) avec repli sur la fiche de l'activité.
  module TrainerHelper
    # 2026-12-16 (Michael) — le statut que voit le formateur. Une activité
    # ARCHIVÉE avant d'avoir eu lieu (statut resté « Planifiée ») n'aura pas
    # lieu : on dit « Archivée », jamais « Planifiée ». Annulée et terminée
    # gardent leur propre statut.
    def trainer_activity_status(activity)
      key = activity.academy_status.to_s
      key = "archived" if activity.archived? && !%w[cancelled done].include?(key)
      label = key == "archived" ? t("my_semisto.trainer.status_archived") : my_semisto_status_label(key)
      { key: key, label: label, color: my_semisto_status_color(key) }
    end

    # Ni « À venir » ni « Passées » : une activité annulée, ou archivée avant
    # d'avoir eu lieu, n'est pas une activité que le formateur anime ou a animée.
    def trainer_activity_withdrawn?(activity, last_day, today)
      return true if activity.academy_cancelled?

      activity.archived? && activity.academy_status != "done" && (last_day.nil? || last_day >= today)
    end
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
