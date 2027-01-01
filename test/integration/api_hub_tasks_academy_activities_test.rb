# frozen_string_literal: true

require "test_helper"

# The Academy activities in « Tâches » (Michael, 2027-01-01): one list per
# activity, the same in its page and here.
class ApiHubTasksAcademyActivitiesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @other = users(:two)
  end

  def activity(name, first:, last: first, status: "confirmed", tasks: true)
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, access: "invite_only",
                              academy_status: status, starts_on: first, ends_on: last)
    project.project_memberships.create!(user: @user)
    project.participant_list_root(creator: @user)
    Academio::SessionTasks.todoset!(project, creator: @user) if tasks
    project
  end

  def task(project, title, due_on: nil, done: false, assignees: [])
    root = Academio::SessionTasks.todoset(project)
    rec = TodoComposer.add!(root.loose_todolist!(creator: @user), creator: @user, attrs: { title: title, due_on: due_on, assignee_ids: assignees.map(&:id) })
    rec.recordable.complete!(by: @user) if done
    rec
  end

  def cards(user = @user)
    get "/api/v1/my/hub_tasks/academy_activities", headers: auth(user)
    assert_response :success
    JSON.parse(response.body)["academy_activities"]
  end

  test "a card tells the state of the activity's one list, by first day" do
    later = activity("Focus", first: Date.current + 60)
    soon = activity("Taille des fruitiers", first: Date.current + 10, last: Date.current + 11)
    task(soon, "Commander les repas")
    task(soon, "Réserver la salle", due_on: Date.current - 1, assignees: [ @user ])
    task(soon, "Annoncer", due_on: Date.current + 3)
    task(soon, "Fixer la date", done: true)

    list = cards
    assert_equal [ "Taille des fruitiers", "Focus" ], list.map { _1["name"] }
    card = list.first
    assert_equal soon.reload.training_root.id, card["id"]
    assert_equal [ 3, 1, 1 ], card.values_at("open", "done", "overdue")
    assert_equal [ "Réserver la salle", "Annoncer" ], card["preview"].map { _1["title"] }
    assert card["dated"] && card["mine"]
    assert_equal [ @user.id ], card["people"].map { _1["id"] }
    assert_equal [ (Date.current + 10).iso8601, (Date.current + 11).iso8601 ], card.values_at("from", "until")
    assert_equal [ 0, 0 ], list.last.values_at("open", "done")
    assert_not card.key?("past")
    assert_equal later.id, list.last["project_id"]
  end

  test "tasks inside a group count, trashed ones and subtasks do not" do
    soon = activity("Taille des fruitiers", first: Date.current + 10)
    root = Academio::SessionTasks.todoset(soon)
    list = Todolist.add_to!(root, creator: @user, title: "Communication")
    group = TodoGroup.add_to!(list, creator: @user, title: "Affiches") rescue nil
    TodoComposer.add!(group || list, creator: @user, attrs: { title: "Dessiner l'affiche" })
    parent = task(soon, "Réserver")
    Recording.compose!(bucket: soon, creator: @user, parent: parent, recordable: Todo.new, title: "Appeler")
    task(soon, "Jetée").trash!
    assert_equal 2, cards.sole["open"]
  end

  test "cancelled, long finished, tidied up or without tasks: no card" do
    activity("Annulée", first: Date.current + 5, status: "cancelled")
    activity("Sans outil", first: Date.current + 5, tasks: false)
    activity("Finie et en ordre", first: Date.current - 10)
    task(activity("Finie, un bilan à faire", first: Date.current - 10), "Envoyer le bilan")
    task(activity("Finie depuis longtemps", first: Date.current - 100), "Oubliée")
    assert_equal [ "Finie, un bilan à faire" ], cards.map { _1["name"] }
  end

  test "only the activities the person can open" do
    activity("Taille des fruitiers", first: Date.current + 10)
    assert_empty cards(@other)
  end

  test "a member who left is refused" do
    @user.member.member_enrollments.find_by!(hub: @hub).update!(left_on: Date.current - 1, leave_reason: "demission")
    get "/api/v1/my/hub_tasks/academy_activities", headers: auth(@user)
    assert_response :forbidden
  end

  test "the activity's tab says where a task comes from" do
    soon = activity("Taille des fruitiers", first: Date.current + 10)
    plain = task(soon, "Réserver")
    calendar = soon.schedule_root!(creator: @user)
    entry = Recording.compose!(bucket: soon, creator: @user, parent: calendar,
                               recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 12, 15, 10)), title: "Préparation").recordable
    decided = entry.meeting_actions.create!(body: "Chercher un verger", created_by: @user).todo_recording
    get "/api/v1/my/academy/sessions/#{soon.reload.training_root.id}/tasks", headers: auth(@user)
    assert_response :success
    rows = JSON.parse(response.body).dig("academy_session_tasks", "todoset", "free", "tasks").index_by { _1["id"] }
    assert_nil rows[plain.id]["origin"]
    assert_equal({ "kind" => "meeting", "on" => "2026-12-15" }, rows[decided.id]["origin"])
  end

  private

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
  end
end
