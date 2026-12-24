require "test_helper"

# Tasks across editions (Michael, 2026-12-24): everything still open from every
# earlier edition of the type, once each, bounded to what this viewer sees.
class MeetingBacklogTest < ActiveSupport::TestCase
  setup do
    @one = users(:one)
    @two = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Weekly")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @one, access: "all_access")
    @project.install_tool!(kind: "todoset", name: "Tâches", creator: @one)
    @schedule = agenda(@project)
    @first = edition(30.days.ago)
    @second = edition(20.days.ago)
    @third = edition(10.days.ago)
    @today = edition(1.hour.from_now)
  end

  def agenda(project) = project.install_tool!(kind: "schedule", name: "Agenda", creator: @one).root_recording

  def edition(at, project: @project, schedule: @schedule)
    Recording.compose!(bucket: project, creator: @one, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: at, meeting_type: @type), title: "Weekly").recordable
  end

  def task(entry, body, owner: @one) = entry.meeting_actions.create!(body: body, created_by: @one, owner: owner)
  def backlog(entry = @today, viewer: @one) = MeetingBacklog.for(entry: entry, viewer: viewer)
  def bodies(...) = backlog(...).tasks.map { |t| t.action.body }

  test "every earlier edition counts, not only the previous one; what is done or dropped is out" do
    task(@first, "Oldest")
    task(@second, "Older", owner: @two)
    task(@third, "Recent")
    task(@first, "Done").complete_task!(by: @one)
    task(@first, "Settled").settle!
    task(@first, "Dropped").abandon!(by: @one)
    task(@first, "Trashed").todo_recording.trash!
    task(@today, "Of today")

    assert_equal %w[Oldest Recent Older], bodies, "the viewer's own first, oldest first"
    assert_equal %w[Older Oldest Recent], bodies(viewer: @two)
    assert_equal %w[Oldest], bodies(@second)
  end

  test "a task kept twice counts once and keeps the age of its first meeting" do
    source = task(@first, "Kept along")
    source.carry_forward!(to: @second, by: @one).carry_forward!(to: @third, by: @one)

    item = backlog.tasks.sole
    assert_equal @third.id, item.action.schedule_entry_id
    assert_equal @first.id, item.since.id
    assert_not item.kept

    item.action.carry_forward!(to: @today, by: @one)
    assert backlog.tasks.sole.kept
    assert_empty backlog.to_sort
    assert_equal 1, Todo.where(id: Recording.where(recordable_type: "Todo", title: "Kept along").select(:recordable_id)).count
  end

  test "keep all carries what is left, whatever its edition" do
    task(@first, "A")
    task(@third, "B", owner: nil)
    assert_equal 2, backlog.keep_all!(by: @one).size
    assert_empty backlog.keep_all!(by: @one)
    assert_equal %w[A B], @today.meeting_actions.map(&:body).sort
  end

  test "handing a task over replaces who carries it, on the task itself" do
    source = task(@first, "Handed over")
    copy = source.carry_forward!(to: @today, by: @one, assignee_id: @two.id)
    assert_equal [ @two.id ], copy.reload.assignee_ids
    assert_equal @two.id, copy.owner_id
    assert_equal source.todo_recording_id, copy.todo_recording_id
  end

  test "dropping trashes the task and undoing restores it" do
    action = task(@first, "Dropped")
    action.abandon!(by: @one)
    assert_equal "trashed", action.todo_recording.reload.status
    assert_equal :abandoned, action.reload.state
    assert_raises(MeetingAction::AlreadySettled) { action.carry_forward!(to: @today, by: @one) }
    assert_not_includes MeetingAction.outstanding, action

    action.take_back!
    assert_equal "active", action.todo_recording.reload.status
    assert action.reload.outstanding?
    assert_includes MeetingAction.outstanding, action
  end

  test "an edition this viewer cannot open stays out" do
    closed = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @one, access: "invite_only")
    task(edition(15.days.ago, project: closed, schedule: agenda(closed)), "Private")
    assert_equal %w[Private], bodies
    assert_empty bodies(viewer: @two)
  end
end
