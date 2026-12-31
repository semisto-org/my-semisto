require "test_helper"

# Meeting comments always notify participants and organizers — voluntary
# Subscription rows may add extras, never shrink that circle.
class ScheduleEntryCommentNotifyTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @member = users(:two)
    hub = hubs(:wallonie)
    @project = Project.create!(hub: hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @member ].each { |u| @project.project_memberships.create!(user: u) }
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: schedule, title: "Réunion",
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now.change(hour: 9),
                                                                  ends_at: 2.days.from_now.change(hour: 10),
                                                                  meeting_mode: true))
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @member.id ])
  end

  test "comment_audience is participants and organizers even without subscriptions" do
    @recording.subscriptions.destroy_all
    assert_equal [ @organizer.id, @member.id ].sort, @recording.comment_audience.map(&:id).sort
    assert @recording.always_notified?(@organizer)
    assert @recording.always_notified?(@member)
  end

  test "commenting notifies every participant who is not the author" do
    @recording.subscriptions.destroy_all

    assert_difference -> { Notification.where(recipient: @organizer, recording: @recording, kind: "comment").count }, 1 do
      assert_no_difference -> { Notification.where(recipient: @member, recording: @recording, kind: "comment").count } do
        Current.set(user: @member) { @recording.comment!(creator: @member, body: "<div>Coucou</div>") }
      end
    end
  end

  test "toggle_subscription! refuses to drop a participant" do
    @recording.subscribe!(@member)
    @recording.toggle_subscription!(@member)
    assert @recording.reload.subscribed?(@member), "participant stays subscribed"
  end

  test "designate_participants! returns the newcomers" do
    @entry.designate_participants!([ @organizer.id ])
    assert_equal [ @member ], @entry.designate_participants!([ @organizer.id, @member.id ])
    assert_empty @entry.designate_participants!([ @organizer.id, @member.id ])
  end
end
