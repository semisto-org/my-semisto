require "test_helper"

# Three days before a meeting, whoever still carries an open task of its type
# hears about it, once, and only when the type asks for it.
class MeetingTasksReminderJobTest < ActiveSupport::TestCase
  NOW = Time.zone.parse("2026-03-02 08:00")

  setup do
    travel_to NOW
    @one = users(:one)
    @two = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Weekly", tasks_reminder_enabled: true)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @one, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @one).root_recording
    @past = edition(NOW - 20.days)
    @next = edition(NOW + 3.days + 2.hours)
    @task = @past.meeting_actions.create!(body: "Appeler la commune", created_by: @one, owner: @two)
  end

  def edition(at)
    Recording.compose!(bucket: @project, creator: @one, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: at, meeting_type: @type), title: "Weekly").recordable
  end

  def received(user) = Notification.where(recipient: user, kind: "meeting_tasks", recording: @next.recording).count

  test "once, to who still carries a task, three days before" do
    MeetingTasksReminderJob.perform_now(now: NOW - 1.day)
    assert_equal 0, received(@two)
    2.times { MeetingTasksReminderJob.perform_now(now: NOW) }
    assert_equal [ 1, 0 ], [ received(@two), received(@one) ]
  end

  test "nobody when the task is done" do
    @task.complete_task!(by: @two)
    MeetingTasksReminderJob.perform_now(now: NOW)
    assert_equal 0, received(@two)
  end

  test "a type that is off sends nothing and sets no marker" do
    @type.update!(tasks_reminder_enabled: false)
    MeetingTasksReminderJob.perform_now(now: NOW)
    assert_equal 0, received(@two)
    assert_nil @next.reload.tasks_reminded_at
  end
end
