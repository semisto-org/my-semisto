require "test_helper"

# LA SOUS-PAGE « PRÉSENCES » DE L'OUTIL FORMATION (epic #1013, phase 2 ; ISC-841).
#
# Il n'existe plus qu'UNE matrice : celle-ci. Elle a quitté la lentille Academio
# pour devenir une sous-page de l'outil, dans le shell Projecto, et la matrice
# compacte qui vivait au bas de `participant_lists#show` a disparu avec le
# `AttendancesController` de la racine qu'elle appelait.
#
# AUCUN nouveau modèle : UI sur Participant × ScheduleEntry × Attendance.
# Couverture serveur (rapide/fiable) : rendu de la grille, persistance du toggle
# (create + bascule présent⇄absent), format Turbo Stream, absence de la matrice
# compacte et de l'ancienne route, garde par l'APPARTENANCE AU PROJET (jamais un
# grant) et isolation hub stricte. Le rendu visuel + screenshots vivent dans le
# system test.
class TrainingAttendanceWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # AUCUN `InterfaceGrant` ici : ISC-838 veut que la sous-page s'ouvre par la
    # seule appartenance au projet. Le grant `academio` ne gouverne plus que la
    # lentille, et sa présence ne doit rien changer à cet écran.

    @activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Formation", creator: @user).root_recording
    @schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording

    @session1 = compose_session("Session 1 — Taille", 3.days.from_now.change(hour: 10))
    @session2 = compose_session("Session 2 — Greffe", 10.days.from_now.change(hour: 14))
    @alice = compose_participant("Alice", "Dupont")
    @bob   = compose_participant("Bob", "Martin")
  end

  test "the matrix renders a row per participant and a column per session" do
    get participant_list_attendance_path(@list)
    assert_response :success
    assert_select "[data-testid=attendance-matrix]"
    assert_select "[data-testid=attendance-participant]", count: 2
    assert_select "[data-testid=attendance-session-head]", count: 2
    # 2 participants × 2 sessions = 4 cellules, toutes « non renseigné » au départ.
    assert_select "[data-testid=attendance-cell][data-state=unmarked]", count: 4
    assert_match "Alice DUPONT", response.body # #1176 (ISC-1104)
    assert_match "Bob MARTIN", response.body
  end

  # ISC-1038 (#1161) — une séance ANNULÉE n'a pas de colonne : il n'y aura
  # personne à pointer, et une colonne vide se lirait comme une séance où tout
  # le monde a manqué. Rétablie, la colonne revient.
  test "la colonne d'une séance annulée n'est pas rendue" do
    @session2.recordable.cancel!(@user)
    get participant_list_attendance_path(@list)
    assert_response :success
    assert_select "[data-testid=attendance-session-head]", count: 1
    assert_no_match(/Session 2 — Greffe/, response.body)

    @session2.recordable.reinstate!(@user)
    get participant_list_attendance_path(@list)
    assert_select "[data-testid=attendance-session-head]", count: 2
  end

  # ISC-841 — la légende à 3 états est CE QUE la matrice compacte ne savait pas
  # dire : elle confondait « absent » et « pas encore saisi ».
  test "the matrix carries the three-state legend" do
    get participant_list_attendance_path(@list)
    assert_select "[data-testid=attendance-legend]"
    assert_match I18n.t("training.attendance.unmarked"), response.body
  end

  test "toggling a cell creates the Attendance as present then flips it to absent" do
    assert_difference -> { Attendance.count }, 1 do
      post toggle_participant_list_attendance_path(@list),
           params: { schedule_entry_recording_id: @session1.id, participant_recording_id: @alice.id }
    end
    assert_redirected_to participant_list_attendance_path(@list)
    att = Attendance.find_by!(schedule_entry: @session1.recordable, participant: @alice.recordable)
    assert att.present, "first toggle marks présent"

    # Deuxième bascule : présent → absent, sans créer de doublon (unicité participant×session).
    assert_no_difference -> { Attendance.count } do
      post toggle_participant_list_attendance_path(@list),
           params: { schedule_entry_recording_id: @session1.id, participant_recording_id: @alice.id }
    end
    refute att.reload.present, "second toggle marks absent"
  end

  test "the toggle answers Turbo Stream by replacing just the cell" do
    post toggle_participant_list_attendance_path(@list),
         params: { schedule_entry_recording_id: @session2.id, participant_recording_id: @bob.id },
         headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_match %(turbo-stream action="replace"), response.body
    assert_match %(target="att-cell-#{@session2.id}-#{@bob.id}"), response.body
  end

  # ISC-841 — la porte vers les présences vit sur la page de l'outil et mène
  # désormais à la SOUS-PAGE, plus à la lentille.
  test "the Formation tool page links to the attendance sub-page" do
    get participant_list_path(@list)
    assert_response :success
    assert_select "a[data-testid=open-attendance][href=?]", "/app/academy/sessions/#{@list.id}/presences"
  end

  # ISC-841 — IL N'EN RESTE QU'UNE. La matrice compacte de la page de l'outil a
  # disparu : plus de tableau de cellules sur `participant_lists#show`, et plus
  # aucun bouton pointant l'ancienne route racine.
  test "the compact matrix is gone from the Formation tool page" do
    get participant_list_path(@list)
    assert_response :success
    assert_select "[data-testid=attendance-cell]", count: 0
    assert_no_match(/action="\/attendances"/, response.body)
  end

  # ISC-841 — `AttendancesController` (racine) n'existe plus : la route est absente
  # du jeu de routes, pas seulement inutilisée.
  test "the root attendances route no longer exists" do
    assert_not Rails.application.routes.url_helpers.respond_to?(:attendances_path),
               "`attendances_path` doit avoir disparu du jeu de routes (ISC-841)"
    assert_not defined?(::AttendancesController), "`AttendancesController` (racine) doit avoir disparu"
  end

  test "empty state when the activity has no participant or no session" do
    empty = Project.create!(hub: @hub, name: "Nouvelle activité", kind: "academy", creator: @user)
    empty.project_memberships.create!(user: @user)
    get participant_list_attendance_path(empty.participant_list_root(creator: @user))
    assert_response :success
    assert_select "[data-testid=attendance-empty]"
    assert_select "[data-testid=attendance-matrix]", count: 0
  end

  # ISC-838 — la garde n'est pas le grant mais l'appartenance au PROJET : un
  # membre du projet SANS grant saisit les présences ; un non-membre reçoit 404.
  test "a project member without the academio grant may open and toggle the matrix" do
    membre = users(:two)
    @activity.project_memberships.create!(user: membre)
    sign_in_as membre
    post switch_hub_path(@hub)

    get participant_list_attendance_path(@list)
    assert_response :success

    assert_difference -> { Attendance.count }, 1 do
      post toggle_participant_list_attendance_path(@list),
           params: { schedule_entry_recording_id: @session1.id, participant_recording_id: @bob.id }
    end
    assert_nil InterfaceGrant.find_by(user: membre, interface: "academio", hub: @hub),
               "la bascule a réussi sans aucun grant `academio`"
  end

  # « Fermer Academy » (décision Michael du 2026-10-05) : une session Academy
  # n'est plus lisible par le reste du hub — exception à #1170. Le non-invité
  # tombe en 404, en lecture comme en écriture.
  test "a non-member of the invite_only activity cannot read it" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    get participant_list_attendance_path(@list)
    assert_response :not_found
  end

  test "hub isolation: an activity from another hub is not reachable" do
    other_hub = hubs(:catalunya)
    foreign = Project.create!(hub: other_hub, name: "Formation Catalane", kind: "academy", creator: @user)
    foreign_list = foreign.participant_list_root(creator: @user)
    get participant_list_attendance_path(foreign_list)
    assert_response :not_found
  end

  test "hub isolation: toggling with a session id from another activity is rejected" do
    other = Project.create!(hub: @hub, name: "Autre activité", kind: "academy", creator: @user)
    other.project_memberships.create!(user: @user)
    other_schedule = other.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    foreign_session = Recording.compose!(bucket: other, creator: @user, parent: other_schedule,
                                         recordable: ScheduleEntry.new(starts_at: 1.day.from_now),
                                         title: "Session étrangère")
    post toggle_participant_list_attendance_path(@list),
         params: { schedule_entry_recording_id: foreign_session.id, participant_recording_id: @alice.id }
    assert_response :not_found
    assert_equal 0, Attendance.count
  end

  # Un outil `participant_list` posé sur un CERCLE n'est pas une formation : il
  # garde exactement l'écran qu'il avait, sans sous-page Présences.
  test "a participant_list on a non-academy project has no attendance sub-page" do
    cercle = Project.create!(hub: @hub, name: "Cercle jardinage", kind: "circle", creator: @user)
    cercle.project_memberships.create!(user: @user)
    liste = cercle.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    get participant_list_attendance_path(liste)
    assert_response :not_found
  end

  private

  def compose_session(title, starts_at)
    Recording.compose!(bucket: @activity, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 2.hours),
                       title: title)
  end

  def compose_participant(first, last)
    contact = Contact.create!(hub: @hub, kind: "person", first_name: first, last_name: last)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                       title: contact.display_name)
  end
end
