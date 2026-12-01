# Materialises a recurring ScheduleEntry "series" parent (🔄) into concrete
# instances (🗓️) off the request cycle (ISC-171).
#
# Why a job: creating a weekly/biweekly series can spawn dozens of instance
# Recordings over the rolling horizon. Doing that inline in the create request
# both slows the response and makes the just-created series stop being the
# "newest" entry. Enqueuing keeps the request lean; the month grid still
# top-ups instances lazily at render time (SchedulesController#top_up_series_
# instances), so the calendar is never empty for a live series in the meantime.
#
# Idempotent: RecurrenceExpander skips occurrences that already have an instance.
class ScheduleExpansionJob < ApplicationJob
  queue_as :default

  #
  # Sans identifiant : la passe de NUIT (config/recurring.yml) qui fait glisser
  # l'horizon de TOUTES les séries vivantes. Sans elle, une série s'arrêtait
  # six mois après sa création — le calendrier de projet complétait au rendu,
  # celui du hub non, et un événement hebdomadaire y disparaissait en avril.
  # Elle ne fait que GLISSER : à partir d'aujourd'hui, jamais le passé
  # (2026-11-28, des réunions d'octobre reposées en double fin novembre).
  def perform(series_id = nil, until_date: nil)
    return expand_all_live_series if series_id.nil?

    series = ScheduleEntry.find_by(id: series_id)
    return unless series&.series?

    RecurrenceExpander.expand!(series, until_date: until_date)
  end

  private

  def expand_all_live_series
    ScheduleEntry.series_parents
                 .where("recurrence_until IS NULL OR recurrence_until >= ?", Date.current)
                 .joins(:recording).merge(Recording.active)
                 .find_each { |series| RecurrenceExpander.expand!(series, from: Date.current) }
  end
end
