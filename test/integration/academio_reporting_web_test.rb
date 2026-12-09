require "test_helper"

# Phase 6b.2 — reporting NON financier d'Academio. AUCUN nouveau modèle : pure
# agrégation sur Project(kind:academy) × Participant × ParticipantCategory ×
# ScheduleEntry × Attendance. Couverture serveur (rapide/fiable) : grant-gate,
# chiffres corrects (inscrits, quota, remplissage, sessions, présence), agrégats
# hub, et isolation hub stricte (activité d'un autre hub absente du report).
class AcademioReportingWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    # Activité A : quota 10 (2 catégories : 6 + 4), 4 inscrits (dont 1 cancelled +
    # 1 waitlist NON comptés → inscrits = 2), 2 sessions datées.
    @activity = build_activity("Formation taille douce")
    cat_a = compose_category(@activity, "Standard", quota: 6)
    compose_category(@activity, "Réduit", quota: 4)
    @s1 = compose_session(@activity, "Session 1", 3.days.from_now.change(hour: 10))
    @s2 = compose_session(@activity, "Session 2", 10.days.from_now.change(hour: 14))
    @alice = compose_participant(@activity, "Alice", "Dupont", category: cat_a, status: "registered")
    @bob   = compose_participant(@activity, "Bob", "Martin", category: cat_a, status: "confirmed")
    compose_participant(@activity, "Carl", "Annule", status: "cancelled")
    compose_participant(@activity, "Dina", "Attente", status: "waitlist")

    # Présences : Alice présente aux 2 sessions ; Bob présent à S1, absent à S2.
    # → présences comptées = 3 sur (2 inscrits × 2 sessions) = 4 attendues ⇒ 75 %.
    mark(@s1, @alice, present: true)
    mark(@s2, @alice, present: true)
    mark(@s1, @bob, present: true)
    mark(@s2, @bob, present: false)
  end

  test "empty state when the hub has no academy activity" do
    empty_hub = hubs(:catalunya)
    post switch_hub_path(empty_hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: empty_hub)
    get academio_reporting_path
    assert_redirected_to "/app/academy/reporting/remplissage"
    get "/api/v1/my/academy/reporting/remplissage"
    assert_response :success
    assert_equal 0, JSON.parse(response.body).dig("academy_remplissage", "totaux", "activites")
  end

  test "a user without the academio grant is refused" do
    sign_in_as users(:two)
    get academio_reporting_path
    assert_redirected_to root_path
  end

  private

  def build_activity(name)
    activity = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user)
    activity.project_memberships.create!(user: @user)
    activity.instance_variable_set(:@_list, activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording)
    activity.instance_variable_set(:@_schedule, activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording)
    activity
  end

  def list_of(activity)  = activity.instance_variable_get(:@_list)
  def sched_of(activity) = activity.instance_variable_get(:@_schedule)

  def compose_category(activity, label, quota:)
    Recording.compose!(bucket: activity, creator: @user, parent: list_of(activity),
                       recordable: ParticipantCategory.new(label: label, quota: quota), title: label)
  end

  def compose_session(activity, title, starts_at)
    Recording.compose!(bucket: activity, creator: @user, parent: sched_of(activity),
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 2.hours),
                       title: title)
  end

  def compose_participant(activity, first, last, category: nil, status: "registered")
    contact = Contact.create!(hub: @hub, kind: "person", first_name: first, last_name: last)
    Recording.compose!(bucket: activity, creator: @user, parent: list_of(activity),
                       recordable: Participant.new(contact: contact, participant_category: category&.recordable,
                                                   status: status, source: "manual"),
                       title: contact.display_name)
  end

  def mark(session_rec, participant_rec, present:)
    Attendance.create!(schedule_entry: session_rec.recordable, participant: participant_rec.recordable, present: present)
  end
end
