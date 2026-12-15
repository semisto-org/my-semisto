# Expands a recurring ScheduleEntry "series" parent (🔄) into concrete instances
# (🗓️) over a date window. Mirrors Basecamp's recurring-to-do model (ISC-171,
# Reference/Basecamp/03-…md §2.3/§2.8): the parent controls the schedule; the
# instances are generated and what users actually see/click in the month grid.
#
# Used both at create time (materialise the first horizon of instances) and at
# render time (idempotent top-up so the grid is never empty for a live series).
class RecurrenceExpander
  # How far ahead we materialise instances by default (Basecamp keeps a rolling
  # horizon rather than generating to infinity).
  DEFAULT_HORIZON = 6.months

  def self.expand!(series, until_date: nil, from: nil)
    new(series).expand!(until_date: until_date, from: from)
  end

  def initialize(series)
    @series = series
  end

  # Generate instances from the series start up to `until_date` (capped by the
  # series' own recurrence_until). Idempotent: skips occurrences that already
  # have an instance recording, and the dates the series remembers as gone
  # (`recurrence_exceptions`). `from` (a Date) leaves earlier occurrences alone:
  # the nightly top-up never rebuilds the past. Returns the instances created.
  def expand!(until_date: nil, from: nil)
    return [] unless @series.series? && @series.starts_at
    horizon = [ until_date, hard_stop ].compact.min || (Date.current + DEFAULT_HORIZON)
    parent_recording = @series.recording
    return [] unless parent_recording

    # Le premier mois se matérialise dans la requête de création, le reste dans
    # un job qui peut démarrer avant qu'elle ait fini (2026-10-26) : sans verrou,
    # les deux liraient « aucune occurrence » et poseraient chacun la leur. Le
    # verrou de ligne sur la série sérialise ; le second voit ce que le premier
    # a écrit et ne refait rien.
    @series.with_lock { expand_locked!(horizon, parent_recording, from) }
  end

  private

  def expand_locked!(horizon, parent_recording, from)
    existing = @series.series_instances.includes(:recording).index_by { |i| i.starts_at&.to_date }
    exceptions = Array(@series.recurrence_exceptions).to_set
    duration = @series.ends_at && @series.starts_at ? (@series.ends_at - @series.starts_at) : nil

    created = []
    occurrences(horizon).each do |occ_start|
      date = occ_start.to_date
      next if from && date < from
      next if existing.key?(date) || exceptions.include?(date)
      created << build_instance(parent_recording, occ_start, duration)
    end
    created
  end

  def hard_stop
    @series.recurrence_until
  end

  # Le calendrier de la règle. Le calcul lui-même vit dans `RecurrenceSchedule`
  # depuis #601 : les to-dos récurrentes en ont besoin sur des Dates, et deux
  # implémentations qui décalent d'un jour ne rougissent nulle part.
  def schedule
    @schedule ||= RecurrenceSchedule.new(
      rule: @series.recurrence, anchor: @series.starts_at, config: @series.recurrence_config
    )
  end

  # The dates on which the series recurs, from its start up to `horizon`, as
  # Times keeping the series' own time of day.
  def occurrences(horizon)
    start = @series.starts_at
    schedule.occurrences_until(horizon).map do |date|
      start + (date - start.to_date).to_i.days
    end
  end

  def build_instance(parent_recording, occ_start, duration)
    instance = ScheduleEntry.new(
      starts_at: occ_start,
      ends_at: duration ? occ_start + duration : nil,
      all_day: @series.all_day,
      location: @series.location,
      # Phase 12 T1 (ISC-810) — le type suit la série : un « Semisto Day »
      # trimestriel engendre des éditions typées, sinon la lignée (liens
      # précédent/suivant, « La dernière fois ») se romprait à chaque occurrence.
      meeting_type_id: @series.meeting_type_id,
      # « Réunion » ou simple événement : choix de la série, pas le défaut de la
      # colonne (`true`) — sans quoi « Les midis Terranova », posés comme simple
      # événement, devenaient des réunions dès la deuxième semaine.
      meeting_mode: @series.meeting_mode,
      pole_id: @series.pole_id,
      recurrence: "none",
      recurrence_role: "instance",
      series_id: @series.id
    )
    rec = Recording.compose!(
      bucket: parent_recording.bucket, creator: parent_recording.creator,
      parent: parent_recording.parent, recordable: instance, title: parent_recording.title
    )
    # Participants are inherited from the series parent.
    @series.participants.each { |u| instance.schedule_entry_participants.create!(user: u) }
    rec
  end
end
