require "test_helper"

# Meeting comments always notify participants and organizers — voluntary
# Subscription rows may add extras, never shrink that circle.
class ScheduleEntryCommentNotifyTest < ActiveSupport::TestCase
  setup do
    @orga = users(:one)
    @membre = users(:two)
    hub = hubs(:wallonie)
    @project = Project.create!(hub: hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @membre ].each { |u| @project.project_memberships.create!(user: u) }
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: schedule, title: "Réunion",
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now.change(hour: 9),
                                                                  ends_at: 2.days.from_now.change(hour: 10),
                                                                  meeting_mode: true))
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @membre.id ])
  end

  test "comment_audience is participants and organizers even without subscriptions" do
    @recording.subscriptions.destroy_all
    assert_equal [ @orga.id, @membre.id ].sort, @recording.comment_audience.map(&:id).sort
    assert @recording.always_notified?(@orga)
    assert @recording.always_notified?(@membre)
  end

  test "commenting notifies every participant who is not the author" do
    @recording.subscriptions.destroy_all

    assert_difference -> { Notification.where(recipient: @orga, recording: @recording, kind: "comment").count }, 1 do
      assert_no_difference -> { Notification.where(recipient: @membre, recording: @recording, kind: "comment").count } do
        Current.set(user: @membre) { @recording.comment!(creator: @membre, body: "<div>Coucou</div>") }
      end
    end
  end

  test "toggle_subscription! refuses to drop a participant" do
    @recording.subscribe!(@membre)
    @recording.toggle_subscription!(@membre)
    assert @recording.reload.subscribed?(@membre), "participant stays subscribed"
  end

  test "designate_participants! returns the newcomers" do
    @entry.designate_participants!([ @orga.id ])
    assert_equal [ @membre ], @entry.designate_participants!([ @orga.id, @membre.id ])
    assert_empty @entry.designate_participants!([ @orga.id, @membre.id ])
  end
end
