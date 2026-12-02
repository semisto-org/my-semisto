require "test_helper"

# Refonte, étape 6 (2026-10-16) — le mode « Jour J » d'une session : l'accueil
# d'une séance sur téléphone. Mêmes Attendance que la matrice des présences.
# Cf. ParticipantLists::DayOfController.
class AcademioJourJWebTest < ActionDispatch::IntegrationTest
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

    @hier = seance("Jour 1", 1.day.ago.change(hour: 9))
    @aujourdhui = seance("Jour 2", Time.current.change(hour: 9))
    @alice = inscrire("Alice", "Dupont", remarks: "Végétarienne, allergie aux noix", email: "alice@example.com")
    @bob = inscrire("Bob", "Martin", email: "bob@example.com")
    inscrire("Zoé", "Attente", status: "waitlist")
  end

  test "la séance du jour s'ouvre, avec les inscrit·es, leurs remarques et les formateur·rices" do
    get participant_list_day_of_path(@list)
    assert_response :success
    assert_select "[data-testid=day-of-seance-chip][aria-current=page]", text: I18n.l(Date.current, format: "%-d %b")
    assert_select "[data-testid=day-of-count]", text: "0 / 2 arrivé·es"
    assert_select "[data-testid=day-of-row]", 2, "la liste d'attente ne vient pas"
    assert_select "[data-testid=day-of-remarks]", text: /allergie aux noix/
    assert_select "[data-testid=day-of-facilitator]", text: /Christophe/
    assert_select "[data-testid=day-of-call][href=?]", "tel:+32470123456"
    link = css_select("[data-testid=day-of-write-group]").first
    assert_match(/\Amailto:\?bcc=alice%40example\.com%2Cbob%40example\.com&subject=Taille%20douce\z/, link["href"])
  end

  test "un pouce coche une arrivée, en Turbo Stream, et la matrice la voit" do
    post toggle_participant_list_day_of_path(@list, seance: @aujourdhui.id, participant: @alice.id),
         headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_match %(target="day-of-row-#{@alice.id}"), response.body
    assert_match "1 / 2 arrivé·es", response.body
    assert Attendance.find_by(schedule_entry: @aujourdhui.recordable, participant: @alice.recordable).present

    get participant_list_attendance_path(@list)
    assert_select "[data-testid=attendance-cell][data-state=present]", 1
    assert_select "[data-testid=open-jour-j]"
  end

  test "une autre séance se choisit ; l'en-tête de session annonce le Jour J" do
    get participant_list_day_of_path(@list, seance: @hier.id)
    assert_select "[data-testid=day-of-seance-chip][aria-current=page]", text: I18n.l(1.day.ago.to_date, format: "%-d %b")

    get participant_list_attendance_path(@list)
    assert_select "[data-testid=session-jour-j][href=?]", "/app/academy/sessions/#{@list.id}/jour-j?seance=#{@aujourdhui.id}"
  end

  test "un projet qui n'est pas une session Academy n'a pas de Jour J" do
    @activity.update_column(:kind, "design")
    get participant_list_day_of_path(@list)
    assert_response :not_found
  end

  private

  def seance(title, starts_at)
    Recording.compose!(bucket: @activity, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 3.hours), title: title)
  end

  def inscrire(first, last, status: "registered", remarks: "", email: nil)
    contact = @hub.contacts.create!(kind: "person", first_name: first, last_name: last, email: email)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: Participant.new(contact: contact, status: status, source: "manual", remarks: remarks),
                       title: contact.display_name)
  end
end
