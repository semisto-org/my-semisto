require "test_helper"

# ISC-1053/1057/1059 (#1167) — PARITÉ DE GESTE POUR L'API, après le renversement
# du 2026-09-09 : une action naît to-do.
#
# Trois faits à prouver ici, et pas ailleurs :
#   • la création répond avec la tâche NÉE et le titre de sa liste — un client
#     sait où atterrit le travail sans second appel ;
#   • `PATCH …/todo` RANGE cette tâche (nominal + quatre refus nommés) ;
#   • `DELETE` d'une action met sa tâche à la CORBEILLE, pas à la poubelle.
#
# Le décor diffère de `api_meeting_actions_test` sur un point, et c'est celui
# qui compte : le projet de la réunion a un outil To-dos, donc la tâche naît.
class ApiMeetingActionTodoTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @reader = users(:two)   # membre simple — c'est LUI qui borne les tests
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @reader ].each { |u| @project.project_memberships.create!(user: u) }
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 9, 9, 30)),
      title: "Weekly Academy")
    @entry = @recording.recordable
    @auth_reader = { "Authorization" => "Bearer #{ApiToken.create!(user: @reader, hub: @hub, name: 'cli-lecteur').raw_token}" }
  end

  def base = "/api/v1/recordings/#{@recording.id}/meeting_actions"

  def target_project(name: "Pépinière-école", access: "all_access", members: [])
    project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @organizer, access: access)
    members.each { |u| project.project_memberships.create!(user: u) }
    todoset = project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
    list = Recording.compose!(bucket: project, creator: @organizer, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ project, list ]
  end

  def create_by_api!(body: "Demander un second devis")
    post base, headers: @auth_reader, params: { body: body }
    assert_response :created
    JSON.parse(response.body)
  end

  # ── ISC-1053 — la création répond avec la tâche née ─────────────────────────

  test "POST — la réponse porte todo_recording_id, le titre de la liste et l'emplacement" do
    payload = create_by_api!

    assert payload["todo_recording_id"].present?, "la tâche naît avec l'action"
    assert_equal "Tâches libres", payload["todolist_title"]
    action = payload["meeting_action"]
    assert_equal payload["todo_recording_id"], action["todo_recording_id"]
    assert_equal "Coordination", action["todo_project"]
    assert_equal "Tâches libres", action["todo_todolist"]
    assert action["assignee_has_project_access"], "sans assigné, il n'y a rien à signaler"
  end

  # ── ISC-1059 — PATCH …/todo : le rangement ─────────────────────────────────

  test "PATCH …/todo range la tâche dans le projet choisi — sans en créer une seconde" do
    target, list = target_project
    action = MeetingAction.find(create_by_api!["meeting_action"]["id"])

    assert_no_difference -> { Todo.count } do
      patch "#{base}/#{action.id}/todo", headers: @auth_reader, params: { todolist_recording_id: list.id }
    end
    assert_response :success
    payload = JSON.parse(response.body)
    assert_equal action.todo_recording_id, payload["todo_recording_id"]
    assert_equal "Pépinière-école", payload["meeting_action"]["todo_project"]
    assert_equal "Aménagements", payload["meeting_action"]["todo_todolist"]
    assert_equal target.id, action.todo_recording.reload.bucket_id
    assert_equal list.id, action.todo_recording.parent_id
  end

  test "PATCH …/todo avec un project_id seul prend la première liste du projet" do
    _target, list = target_project
    action = MeetingAction.find(create_by_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", headers: @auth_reader, params: { project_id: list.bucket_id }
    assert_response :success
    assert_equal list.id, action.todo_recording.reload.parent_id
  end

  test "PATCH …/todo vers un projet hors accès est un 422 project_off_limits" do
    _closed, closed_list = target_project(name: "Comité restreint", access: "invite_only", members: [ @organizer ])
    action = MeetingAction.find(create_by_api!["meeting_action"]["id"])
    before = action.todo_recording.parent_id

    patch "#{base}/#{action.id}/todo", headers: @auth_reader, params: { todolist_recording_id: closed_list.id }
    assert_response :unprocessable_content
    assert_equal "project_off_limits", JSON.parse(response.body).dig("error", "code")
    assert_equal before, action.todo_recording.reload.parent_id
  end

  test "PATCH …/todo vers un projet sans liste est un 422 no_todolist" do
    without = Project.create!(hub: @hub, name: "Sans to-dos", kind: "circle", creator: @organizer, access: "all_access")
    action = MeetingAction.find(create_by_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", headers: @auth_reader, params: { project_id: without.id }
    assert_response :unprocessable_content
    assert_equal "no_todolist", JSON.parse(response.body).dig("error", "code")
  end

  test "PATCH …/todo sur une action SANS tâche est un 422 no_todo" do
    bare = Project.create!(hub: @hub, name: "Sans outils", kind: "circle", creator: @organizer, access: "invite_only")
    [ @organizer, @reader ].each { |u| bare.project_memberships.find_or_create_by!(user: u) }
    calendar = bare.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    rec = Recording.compose!(bucket: bare, creator: @organizer, parent: calendar,
                             recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Réunion nue")
    action = rec.recordable.meeting_actions.create!(body: "Sans tâche", created_by: @organizer)
    _target, list = target_project

    patch "/api/v1/recordings/#{rec.id}/meeting_actions/#{action.id}/todo",
          headers: @auth_reader, params: { todolist_recording_id: list.id }
    assert_response :unprocessable_content
    assert_equal "no_todo", JSON.parse(response.body).dig("error", "code")
  end

  test "PATCH …/todo — 404 sur un autre hub, 401 sans jeton, 403 sans le scope projecto" do
    _target, list = target_project
    action = MeetingAction.find(create_by_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", params: { todolist_recording_id: list.id }
    assert_response :unauthorized

    without_scope = ApiToken.create!(user: @reader, hub: @hub, name: "cli-etroit", scopes: [ "planto" ])
    patch "#{base}/#{action.id}/todo",
          headers: { "Authorization" => "Bearer #{without_scope.raw_token}" },
          params: { todolist_recording_id: list.id }
    assert_response :forbidden

    elsewhere = users(:one)
    Membership.find_or_create_by!(user: elsewhere, hub: hubs(:catalunya)) { |m| m.role = "member" }
    token_elsewhere = ApiToken.create!(user: elsewhere, hub: hubs(:catalunya), name: "cli-ailleurs")
    patch "#{base}/#{action.id}/todo",
          headers: { "Authorization" => "Bearer #{token_elsewhere.raw_token}" },
          params: { todolist_recording_id: list.id }
    assert_response :not_found
  end

  # ── ISC-1057 — la tâche suit sa ligne à la corbeille ───────────────────────

  # ── Michael, 2026-12-17 — « Ranger » dans les Tâches du collectif ──────────

  def collective_list(title = "Grange")
    library = Library.ensure_for!(@hub, creator: @organizer)
    todoset = library.ensure_todoset!(@organizer)
    [ library, Todolist.add_to!(todoset, creator: @organizer, title: title) ]
  end

  test "PATCH …/todo range la tâche dans une liste des Tâches du collectif" do
    library, list = collective_list
    action = MeetingAction.find(create_by_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", headers: @auth_reader, params: { todolist_recording_id: list.id }
    assert_response :success
    todo = action.todo_recording.reload
    assert_equal library, todo.bucket
    assert_equal list.id, todo.parent_id
    assert_equal "Tâches du collectif", JSON.parse(response.body)["meeting_action"]["todo_project"]
  end

  test "un membre qui a quitté le collectif ne range pas dans ses Tâches" do
    _library, list = collective_list
    action = MeetingAction.find(create_by_api!["meeting_action"]["id"])
    @reader.member.member_enrollments.find_by!(hub: @hub).update!(left_on: Date.current - 1, leave_reason: "demission")

    patch "#{base}/#{action.id}/todo", headers: @auth_reader, params: { todolist_recording_id: list.id }
    assert_response :unprocessable_content
    assert_equal "project_off_limits", JSON.parse(response.body).dig("error", "code")
    assert_equal "Project", action.todo_recording.reload.bucket_type
  end

  test "un id de liste du collectif ne passe jamais pour une liste de projet" do
    _library, list = collective_list
    action = MeetingAction.find(create_by_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", headers: @auth_reader, params: { todolist_recording_id: list.id, project_id: @project.id }
    assert_response :unprocessable_content
  end

  test "une action sans tâche en fait une dans une liste du collectif" do
    library, list = collective_list
    bare = Project.create!(hub: @hub, name: "Sans outils", kind: "circle", creator: @organizer, access: "invite_only")
    [ @organizer, @reader ].each { |u| bare.project_memberships.find_or_create_by!(user: u) }
    calendar = bare.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    rec = Recording.compose!(bucket: bare, creator: @organizer, parent: calendar,
                             recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Réunion nue")
    action = rec.recordable.meeting_actions.create!(body: "Réparer la brouette", created_by: @organizer)

    post "/api/v1/recordings/#{rec.id}/meeting_actions/#{action.id}/promote",
         headers: @auth_reader, params: { todolist_recording_id: list.id }
    assert_response :success
    todo = action.reload.todo_recording
    assert_equal library, todo.bucket
    assert_equal list.id, todo.parent_id
  end

  test "la page de la réunion offre les listes du collectif avec leurs tâches ouvertes" do
    library, list = collective_list
    TodoComposer.add!(list, creator: @organizer, attrs: { title: "Trier les outils" })
    get "/api/v1/my/meetings/#{@recording.id}", headers: @auth_reader
    assert_response :success
    targets = JSON.parse(response.body).dig("meeting", "task_targets")
    assert_equal [ { "id" => list.id, "title" => "Grange", "open_count" => 1 } ], targets["collective_lists"]
    assert_equal library.todoset_recording_id, targets["collective_todoset_id"]
  end

  test "DELETE d'une action met sa tâche à la corbeille" do
    action = MeetingAction.find(create_by_api!["meeting_action"]["id"])
    todo_recording = action.todo_recording

    delete "#{base}/#{action.id}", headers: @auth_reader
    assert_response :no_content
    assert_equal "trashed", todo_recording.reload.status
  end

  # ── ISC-1059 — la spec OpenAPI documente la route neuve ────────────────────

  test "la route est documentée dans l'OpenAPI servi" do
    get "/api/v1/openapi", headers: @auth_reader
    assert_response :success
    spec = JSON.parse(response.body)
    path = spec.dig("paths", "/recordings/{recording_id}/meeting_actions/{id}/todo")
    assert path.present?, "la route neuve doit être documentée"
    assert path.key?("patch")
    assert_match(/project_id/, path.dig("patch", "summary"))
  end
end
