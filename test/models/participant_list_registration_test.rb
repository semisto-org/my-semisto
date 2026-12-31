require "test_helper"

# Public registration stays open through the last day of the activity
# (end date of the latest live session, or the fiche dates when there is none).
class ParticipantListRegistrationTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @activity = Project.create!(hub: hubs(:wallonie), name: "Taille de mars", kind: "academy",
                                registration_mode: "open", academy_status: "planned", creator: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)
                     .root_recording.recordable
  end

  test "sans date, le mode ouvert laisse le formulaire public ouvert" do
    assert_not @activity.academy_sessions_past?
    assert_predicate @list, :registration_open?
  end

  test "on s'inscrit encore le dernier jour, plus le lendemain" do
    class_session!(Date.new(2025, 3, 3), Date.new(2025, 3, 7))

    travel_to Time.zone.local(2025, 3, 7, 18, 0) do
      assert_not @activity.academy_sessions_past?
      assert_predicate @list, :registration_open?
    end

    travel_to Time.zone.local(2025, 3, 8, 9, 0) do
      assert_predicate @activity, :academy_sessions_past?
      assert_not @list.registration_open?
    end
  end

  test "une séance en cours ou à venir rouvre, même après des séances passées" do
    class_session!(Date.new(2025, 3, 3), Date.new(2025, 3, 7))
    class_session!(Date.current - 1, Date.current + 2)
    assert_not @activity.academy_sessions_past?
    assert_predicate @list, :registration_open?
  end

  test "sans séance, le dernier jour de la fiche ferme aussi" do
    past = activity!(ends_on: Date.current - 1)
    assert_predicate past, :academy_sessions_past?
    assert_not list_of(past).registration_open?

    today = activity!(ends_on: Date.current)
    assert_not today.academy_sessions_past?
    assert_predicate list_of(today), :registration_open?
  end

  test "le mode fermé prime sur des séances à venir" do
    @activity.update!(registration_mode: "closed")
    class_session!(Date.current + 3, Date.current + 5)
    assert_not @list.registration_open?
  end

  test "une activité annulée ne prend plus d'inscription" do
    @activity.update!(academy_status: "cancelled")
    class_session!(Date.current + 3, Date.current + 5)
    assert_not @list.registration_open?
  end

  private

  def activity!(**attrs)
    Project.create!(hub: hubs(:wallonie), name: "Fiche #{attrs[:ends_on]}", kind: "academy",
                    registration_mode: "open", academy_status: "planned", creator: @user, **attrs)
  end

  def list_of(project)
    project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording.recordable
  end

  def class_session!(start, finish = start)
    Recording.compose!(bucket: @activity, creator: @user,
                       recordable: ScheduleEntry.new(starts_at: start.in_time_zone.change(hour: 9),
                                                     ends_at: finish.in_time_zone.change(hour: 17)))
  end
end
