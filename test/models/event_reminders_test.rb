require "test_helper"

# Michael, 2026-11-16 : une seule notification de rappel par événement, les
# rappels d'événements terminés passent en lu, et les doublons existants se
# rangent (voir EventReminders).
class EventRemindersTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
    @guest = users(:two)
    @project = Project.create!(hub: @hub, name: "Rappels", kind: "circle", creator: @creator)
    @project.project_memberships.create!(user: @creator)
    @project.project_memberships.create!(user: @guest)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @creator).root_recording
  end

  def make_event(starts_at:, ends_at: nil, all_day: false, title: "Les midis")
    entry = Recording.compose!(
      bucket: @project, creator: @creator, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: all_day,
                                    recurrence: "none", recurrence_role: "standalone"),
      title: title
    )
    entry.recordable.participants << @guest
    entry
  end

  def reminders_for(recording)
    Notification.where(recipient: @guest, recording: recording, kind: "reminder")
  end

  test "les rappels successifs d'un événement se remplacent : une seule ligne, remontée et non lue" do
    start = Time.current.change(sec: 0) + 2.days
    event = make_event(starts_at: start)

    travel_to(start - 1.day) { ScheduleReminderJob.perform_now }
    first = reminders_for(event).sole
    first.mark_read!

    travel_to(start - 1.hour) { ScheduleReminderJob.perform_now }
    travel_to(start - 15.minutes) { ScheduleReminderJob.perform_now }

    last = reminders_for(event).sole
    assert_not_equal first.id, last.id
    assert last.unread?, "le rappel qui remplace est de nouveau non lu"
  end

  test "le rappel J-5 aux organisateurs est remplacé par le rappel de la veille" do
    start = Time.current.change(sec: 0) + 3.days
    event = make_event(starts_at: start)
    event.recordable.update!(meeting_type: @hub.meeting_types.create!(name: "Les midis", organizer_reminder_enabled: true))
    event.recordable.designate_organizers!([ @guest.id ])
    ScheduleEntryOrganizer.where(schedule_entry: event.recordable).update_all(reminded_at: nil)
    Notification.where(recipient: @guest).delete_all

    travel_to(start - 4.days) { OrganizerReminderJob.perform_now }
    assert_equal 1, reminders_for(event).count
    travel_to(start - 1.day) { ScheduleReminderJob.perform_now }
    assert_equal 1, reminders_for(event).count
  end

  test "deux événements gardent chacun leur rappel" do
    start = Time.current.change(sec: 0) + 2.days
    a = make_event(starts_at: start, title: "A")
    b = make_event(starts_at: start, title: "B")

    ScheduleReminderJob.perform_now(now: start - 1.hour)

    assert_equal 1, reminders_for(a).count
    assert_equal 1, reminders_for(b).count
  end

  test "un rappel d'événement terminé passe en lu, pas celui d'un événement à venir ou en cours" do
    now = Time.current
    finished = make_event(starts_at: now - 3.hours, ends_at: now - 2.hours)
    without_end = make_event(starts_at: now - 2.hours)
    in_progress = make_event(starts_at: now - 30.minutes, ends_at: now + 30.minutes)
    upcoming = make_event(starts_at: now + 1.day)
    yesterday_integer_day = make_event(starts_at: (now - 1.day).beginning_of_day, all_day: true)
    today_integer_day = make_event(starts_at: now.beginning_of_day, all_day: true)
    [ finished, without_end, in_progress, upcoming, yesterday_integer_day, today_integer_day ].each do |r|
      Notification.create!(recipient: @guest, recording: r, kind: "reminder", actor: @creator)
    end

    assert_equal 3, EventReminders.expire_past!(now)

    assert reminders_for(finished).sole.read?
    assert reminders_for(without_end).sole.read?
    assert reminders_for(yesterday_integer_day).sole.read?
    assert reminders_for(in_progress).sole.unread?
    assert reminders_for(upcoming).sole.unread?
    assert reminders_for(today_integer_day).sole.unread?
  end

  test "une réunion close fait passer son rappel en lu" do
    event = make_event(starts_at: Time.current - 10.minutes, ends_at: Time.current + 1.hour)
    Notification.create!(recipient: @guest, recording: event, kind: "reminder", actor: @creator)
    event.recordable.update_column(:meeting_ended_at, Time.current)

    EventReminders.expire_past!
    assert reminders_for(event).sole.read?
  end

  test "le tour de ScheduleReminderJob range les rappels passés" do
    event = make_event(starts_at: Time.current - 3.hours, ends_at: Time.current - 2.hours)
    Notification.create!(recipient: @guest, recording: event, kind: "reminder", actor: @creator)

    ScheduleReminderJob.perform_now
    assert reminders_for(event).sole.read?
  end

  test "le nettoyage garde le rappel le plus récent par personne et par événement, et seulement les rappels d'événements" do
    event = make_event(starts_at: Time.current + 2.days)
    other = make_event(starts_at: Time.current + 2.days, title: "Autre")
    3.times { Notification.create!(recipient: @guest, recording: event, kind: "reminder", actor: @creator) }
    Notification.create!(recipient: @creator, recording: event, kind: "reminder", actor: @creator)
    Notification.create!(recipient: @guest, recording: other, kind: "reminder", actor: @creator)
    2.times { Notification.create!(recipient: @guest, recording: event, kind: "comment", actor: @creator) }
    newest = reminders_for(event).maximum(:id)

    assert_equal 2, EventReminders.duplicates.count
    assert_equal 2, EventReminders.collapse_duplicates!

    assert_equal [ newest ], reminders_for(event).pluck(:id)
    assert_equal 1, Notification.where(recipient: @creator, recording: event, kind: "reminder").count
    assert_equal 1, reminders_for(other).count
    assert_equal 2, Notification.where(recipient: @guest, recording: event, kind: "comment").count
  end
end
