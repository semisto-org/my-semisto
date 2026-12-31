require "test_helper"

# Refonte, étape 6 (2026-10-16) — le mode « Jour J » d'une session : l'accueil
# d'une séance sur téléphone. Mêmes Attendance que la matrice des présences.
# Cf. ParticipantLists::DayOfController.
class AcademioEventDayWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @christophe = @hub.contacts.create!(kind: "person", first_name: "Christophe", last_name: "Taille",
                                        phone: "+32 470 12 34 56", email: "christophe@example.com")
    @activity = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user,
                                facilitator_ids: [ @christophe.id ])
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Formation", creator: @user).root_recording
    @schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording

    @yesterday = class_session("Jour 1", 1.day.ago.change(hour: 9))
    @today = class_session("Jour 2", Time.current.change(hour: 9))
    @alice = register("Alice", "Dupont", remarks: "Végétarienne, allergie aux noix", email: "alice@example.com")
    @bob = register("Bob", "Martin", email: "bob@example.com")
    register("Zoé", "Attente", status: "waitlist")
  end

  # L'écran du Jour J est en React (`/app/academy/sessions/:id/day-of`, lu par
  # `GET /api/v1/my/academy/sessions/:id/jour_j`, cf. api_my_academy_attendances_test) :
  # l'adresse v1 y mène, la séance choisie en paramètre.
  test "l'adresse v1 du Jour J mène à l'écran React, séance conservée" do
    get participant_list_day_of_path(@list)
    assert_redirected_to "/app/academy/sessions/#{@list.id}/day-of"
    get participant_list_day_of_path(@list, seance: @yesterday.id, autre: "x")
    assert_redirected_to "/app/academy/sessions/#{@list.id}/day-of?class=#{@yesterday.id}"
  end

  test "un pouce coche une arrivée, en Turbo Stream, et la matrice la voit" do
    post toggle_participant_list_day_of_path(@list, seance: @today.id, participant: @alice.id),
         headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_match %(target="day-of-row-#{@alice.id}"), response.body
    assert_match "1 / 2 arrivé·es", response.body
    assert Attendance.find_by(schedule_entry: @today.recordable, participant: @alice.recordable).present
  end

  test "un projet qui n'est pas une session Academy n'a pas de Jour J" do
    @activity.update_column(:kind, "design")
    get participant_list_day_of_path(@list)
    assert_response :not_found
  end

  private

  def class_session(title, starts_at)
    Recording.compose!(bucket: @activity, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 3.hours), title: title)
  end

  def register(first, last, status: "registered", remarks: "", email: nil)
    contact = @hub.contacts.create!(kind: "person", first_name: first, last_name: last, email: email)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: Participant.new(contact: contact, status: status, source: "manual", remarks: remarks),
                       title: contact.display_name)
  end
end
