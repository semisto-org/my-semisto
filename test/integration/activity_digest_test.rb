require "test_helper"

# 2026-10-28 (Michael) — « Activité » = L'ESSENTIEL d'une période : messages
# publiés, événements qui ont eu lieu (et qui y était), tâches terminées, heures
# prestées. Le bruit (créations de tâches, déplacements) reste dans le fil complet.
class ActivityDigestTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @todoset = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset, title: "Liste", recordable: Todolist.new)

    @prive = Project.create!(hub: @hub, name: "Projet secret", kind: "circle", creator: users(:two), access: "invite_only")
  end

  def publish_message(titre, at: Time.current, bucket: @project, parent: @board)
    r = Recording.compose!(bucket: bucket, creator: @user, parent: parent, title: titre, recordable: Message.new(body: "Corps de #{titre}"))
    r.update_columns(created_at: at)
    r
  end

  def todo(titre, completed_at: nil)
    Recording.compose!(bucket: @project, creator: @user, parent: @list, title: titre,
                       recordable: Todo.new(completed: completed_at.present?, completed_at: completed_at,
                                            completer: (@user if completed_at)))
  end

  def evenement(titre, starts_at:, cancelled: false)
    entry = ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 1.hour,
                              cancelled_at: (Time.current if cancelled))
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule, title: titre, recordable: entry)
    entry
  end

  def pointer(heures, worked_on:, user: @user)
    Recording.compose!(bucket: @project, creator: user, parent: nil, title: "Pointage",
                       recordable: Timesheet.new(user: user, hours: heures, worked_on: worked_on, billable: false))
  end

  test "la page Activité montre l'essentiel de la période, sans le bruit" do
    publish_message("Nouvelles de la semaine", at: 2.days.ago)
    publish_message("Vieille annonce", at: 20.days.ago)
    todo("Tâche terminée hier", completed_at: 1.day.ago)
    todo("Tâche seulement créée")
    passe = evenement("Réunion d'équipe", starts_at: 3.days.ago)
    passe.schedule_entry_participants.create!(user: users(:two))
    evenement("Réunion annulée", starts_at: 2.days.ago, cancelled: true)
    evenement("Réunion à venir", starts_at: 2.days.from_now)
    pointer(3.5, worked_on: Date.current - 1)
    pointer(2, worked_on: Date.current - 1, user: users(:two))

    get activity_path
    assert_response :success
    assert_select "[data-testid=activity-digest]", 1

    assert_select "[data-testid=digest-message]", 1
    assert_select "[data-testid=digest-messages]", text: /Nouvelles de la semaine/
    assert_select "[data-testid=digest-todo]", 1
    assert_select "[data-testid=digest-todos]", text: /Tâche terminée hier/
    assert_no_match "Tâche seulement créée", response.body
    assert_select "[data-testid=digest-event]", 1
    assert_select "[data-testid=digest-events]", text: /Réunion d'équipe/
    assert_select "[data-testid=digest-event-people]", text: /1 invités?/
    assert_select "[data-testid=digest-hours-person]", 2
    assert_select "[data-testid=digest-hours-total]", text: /5,5 h/
    assert_select "[data-testid=digest-feed-link][href=?]", activity_feed_path
  end

  test "la période élargit la fenêtre : 30 jours rend la vieille annonce" do
    publish_message("Vieille annonce", at: 20.days.ago)
    get activity_path(period: 7)
    assert_select "[data-testid=digest-empty]", 1

    get activity_path(period: 30)
    assert_select "[data-testid=digest-message]", 1
    assert_select "[data-testid=digest-period-30][aria-current=true]", 1
  end

  test "une période inconnue retombe sur 7 jours" do
    get activity_path(period: 365)
    assert_select "[data-testid=digest-period-7][aria-current=true]", 1
  end

  test "un projet invite_only dont on n'est pas membre reste invisible" do
    board = @prive.install_tool!(kind: "message_board", name: "Annonces", creator: users(:two)).root_recording
    Recording.compose!(bucket: @prive, creator: users(:two), parent: board, title: "Message confidentiel",
                       recordable: Message.new(body: "Secret"))
    Membership.where(user: @user, hub: @hub).update_all(role: "member")

    get activity_path(period: 30)
    assert_no_match "Message confidentiel", response.body
  end

  test "l'onglet Activité d'un projet rend l'essentiel du projet, et le fil complet à part" do
    publish_message("Annonce du projet", at: 1.day.ago)
    get project_activity_path(@project)
    assert_response :success
    assert_select "turbo-frame#projet-activite [data-testid=activity-digest]", 1
    assert_select "[data-testid=digest-message]", 1
    assert_select "[data-testid=digest-feed-link][href=?][data-turbo-frame=projet-activite]", feed_project_activity_path(@project)

    get feed_project_activity_path(@project)
    assert_response :success
    assert_select "turbo-frame#projet-activite [data-testid=feed-essentials-link]", 1
  end
end
