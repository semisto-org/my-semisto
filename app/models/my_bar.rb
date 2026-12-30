# v2 « My Bar », the personal bar at the bottom of every team screen
# (frontend/src/app/MyBar.tsx): what it shows before any panel opens, and the
# days of the Agenda panel. No reading rule is rewritten here:
#   · task counts come from « Mes tâches » (`MesTaches#ouvertes`), all hubs
#     merged, with the buckets of that screen: `today` is « Ma journée »
#     (overdue, due today, or starred), `overdue` is due before today, `week` is
#     due in the next seven days;
#   · events are « Mon agenda » (`AgendaPersonnel`, scope moi, events only), all
#     hubs merged, from today for DAYS days; `next_event` is today's first event
#     that is not over (all-day and cancelled events never count);
#   · `hours_today` is the sum of my timesheets of today in the current hub
#     (`MyTimesheetsReport.todays_timesheets`, the « Nouveau timesheet » form),
#     nil when the reader may not log time (no projecto scope);
#   · a video link is read in an event's notes only with projecto too.
class MyBar
  DAYS = 7
  # An event without an end lasts an hour (`ScheduleEntry#ongoing?`).
  DEFAULT_DURATION = 1.hour

  attr_reader :user, :hub, :today

  # `projecto`: the reader carries it here. Without it, no hours and no video
  # link read in an event's notes (the meeting page requires it).
  def initialize(user, hub, projecto: true, now: Time.current)
    @user = user
    @hub = hub
    @projecto = projecto
    @now = now.in_time_zone
    @today = @now.to_date
  end

  def as_json(*)
    {
      date: today.iso8601,
      tasks: task_counts,
      next_event: next_event,
      events: events,
      poles: agenda.poles_seen,
      hours_today: hours_today
    }
  end

  def task_counts
    open = MesTaches.new(user).ouvertes
    lines = open[:taches].map { |t| [ t[:due_on], t[:prioritaire] ] } + open[:rappels].map { |r| [ r[:due_on], false ] }
    {
      today: lines.count { |due, starred| starred || (due && due <= today) },
      overdue: lines.count { |due, _| due && due < today },
      week: lines.count { |due, _| due && due > today && due <= today + 7 }
    }
  end

  def events = agenda.evenements

  # Today's first event still to come or under way: { id, title, starts_at,
  # ends_at, location, video_url, openable, hub_id, state (soon|ongoing) }.
  def next_event
    event = events.find { |e| e[:starts_at][0, 10] == today.iso8601 && countable?(e) && !over?(e) }
    return nil unless event

    event.slice(:id, :title, :starts_at, :ends_at, :location, :video_url, :openable, :hub_id)
         .merge(state: Time.iso8601(event[:starts_at]) <= @now ? "ongoing" : "soon")
  end

  def hours_today
    return nil unless @projecto

    MyTimesheetsReport.todays_timesheets(user, hub).sum { |t| t.hours.to_f }
  end

  private

  def agenda
    @agenda ||= AgendaPersonnel.new(user, debut: today, fin: today + (DAYS - 1), scope: "mine", show: "events", visio_notes: @projecto)
  end

  def countable?(event) = !event[:all_day] && !event[:cancelled]

  def over?(event)
    return true if event[:ended]

    starts = Time.iso8601(event[:starts_at])
    ends = event[:ends_at] ? Time.iso8601(event[:ends_at]) : starts + DEFAULT_DURATION
    ends <= @now
  end
end
