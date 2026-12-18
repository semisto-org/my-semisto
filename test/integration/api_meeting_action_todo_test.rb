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
    @orga = users(:one)
    @lecteur = users(:two)   # membre simple — c'est LUI qui borne les tests
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 9, 9, 9, 30)),
      title: "Weekly Academy")
    @entry = @recording.recordable
    @auth_lecteur = { "Authorization" => "Bearer #{ApiToken.create!(user: @lecteur, hub: @hub, name: 'cli-lecteur').raw_token}" }
  end

  def base = "/api/v1/recordings/#{@recording.id}/meeting_actions"

  def projet_cible(name: "Pépinière-école", access: "all_access", membres: [])
    projet = Project.create!(hub: @hub, name: name, kind: "circle", creator: @orga, access: access)
    membres.each { |u| projet.project_memberships.create!(user: u) }
    todoset = projet.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
    liste = Recording.compose!(bucket: projet, creator: @orga, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ projet, liste ]
  end

  def creer_par_api!(body: "Demander un second devis")
    post base, headers: @auth_lecteur, params: { body: body }
    assert_response :created
    JSON.parse(response.body)
  end

  # ── ISC-1053 — la création répond avec la tâche née ─────────────────────────

  test "POST — la réponse porte todo_recording_id, le titre de la liste et l'emplacement" do
    payload = creer_par_api!

    assert payload["todo_recording_id"].present?, "la tâche naît avec l'action"
    assert_equal "Weekly Academy du 9 septembre 2026", payload["todolist_title"]
    action = payload["meeting_action"]
    assert_equal payload["todo_recording_id"], action["todo_recording_id"]
    assert_equal "Coordination", action["todo_project"]
    assert_equal "Weekly Academy du 9 septembre 2026", action["todo_todolist"]
    assert action["assignee_has_project_access"], "sans assigné, il n'y a rien à signaler"
  end

  # ── ISC-1059 — PATCH …/todo : le rangement ─────────────────────────────────

  test "PATCH …/todo range la tâche dans le projet choisi — sans en créer une seconde" do
    cible, liste = projet_cible
    action = MeetingAction.find(creer_par_api!["meeting_action"]["id"])

    assert_no_difference -> { Todo.count } do
      patch "#{base}/#{action.id}/todo", headers: @auth_lecteur, params: { todolist_recording_id: liste.id }
    end
    assert_response :success
    payload = JSON.parse(response.body)
    assert_equal action.todo_recording_id, payload["todo_recording_id"]
    assert_equal "Pépinière-école", payload["meeting_action"]["todo_project"]
    assert_equal "Aménagements", payload["meeting_action"]["todo_todolist"]
    assert_equal cible.id, action.todo_recording.reload.bucket_id
    assert_equal liste.id, action.todo_recording.parent_id
  end

  test "PATCH …/todo avec un project_id seul prend la première liste du projet" do
    _cible, liste = projet_cible
    action = MeetingAction.find(creer_par_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", headers: @auth_lecteur, params: { project_id: liste.bucket_id }
    assert_response :success
    assert_equal liste.id, action.todo_recording.reload.parent_id
  end

  test "PATCH …/todo vers un projet hors accès est un 422 project_off_limits" do
    _ferme, liste_fermee = projet_cible(name: "Comité restreint", access: "invite_only", membres: [ @orga ])
    action = MeetingAction.find(creer_par_api!["meeting_action"]["id"])
    avant = action.todo_recording.parent_id

    patch "#{base}/#{action.id}/todo", headers: @auth_lecteur, params: { todolist_recording_id: liste_fermee.id }
    assert_response :unprocessable_content
    assert_equal "project_off_limits", JSON.parse(response.body).dig("error", "code")
    assert_equal avant, action.todo_recording.reload.parent_id
  end

  test "PATCH …/todo vers un projet sans liste est un 422 no_todolist" do
    sans = Project.create!(hub: @hub, name: "Sans to-dos", kind: "circle", creator: @orga, access: "all_access")
    action = MeetingAction.find(creer_par_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", headers: @auth_lecteur, params: { project_id: sans.id }
    assert_response :unprocessable_content
    assert_equal "no_todolist", JSON.parse(response.body).dig("error", "code")
  end

  test "PATCH …/todo sur une action SANS tâche est un 422 no_todo" do
    nu = Project.create!(hub: @hub, name: "Sans outils", kind: "circle", creator: @orga, access: "all_access")
    calendrier = nu.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    rec = Recording.compose!(bucket: nu, creator: @orga, parent: calendrier,
                             recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Réunion nue")
    action = rec.recordable.meeting_actions.create!(body: "Sans tâche", created_by: @orga)
    _cible, liste = projet_cible

    patch "/api/v1/recordings/#{rec.id}/meeting_actions/#{action.id}/todo",
          headers: @auth_lecteur, params: { todolist_recording_id: liste.id }
    assert_response :unprocessable_content
    assert_equal "no_todo", JSON.parse(response.body).dig("error", "code")
  end

  test "PATCH …/todo — 404 sur un autre hub, 401 sans jeton, 403 sans le scope projecto" do
    _cible, liste = projet_cible
    action = MeetingAction.find(creer_par_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", params: { todolist_recording_id: liste.id }
    assert_response :unauthorized

    sans_scope = ApiToken.create!(user: @lecteur, hub: @hub, name: "cli-etroit", scopes: [ "planto" ])
    patch "#{base}/#{action.id}/todo",
          headers: { "Authorization" => "Bearer #{sans_scope.raw_token}" },
          params: { todolist_recording_id: liste.id }
    assert_response :forbidden

    ailleurs = users(:one)
    Membership.find_or_create_by!(user: ailleurs, hub: hubs(:catalunya)) { |m| m.role = "member" }
    jeton_ailleurs = ApiToken.create!(user: ailleurs, hub: hubs(:catalunya), name: "cli-ailleurs")
    patch "#{base}/#{action.id}/todo",
          headers: { "Authorization" => "Bearer #{jeton_ailleurs.raw_token}" },
          params: { todolist_recording_id: liste.id }
    assert_response :not_found
  end

  # ── ISC-1057 — la tâche suit sa ligne à la corbeille ───────────────────────

  # ── Michael, 2026-12-17 — « Ranger » dans les Tâches du collectif ──────────

  def liste_du_collectif(titre = "Grange")
    library = Library.ensure_for!(@hub, creator: @orga)
    todoset = library.ensure_todoset!(@orga)
    [ library, Todolist.add_to!(todoset, creator: @orga, title: titre) ]
  end

  test "PATCH …/todo range la tâche dans une liste des Tâches du collectif" do
    library, liste = liste_du_collectif
    action = MeetingAction.find(creer_par_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", headers: @auth_lecteur, params: { todolist_recording_id: liste.id }
    assert_response :success
    todo = action.todo_recording.reload
    assert_equal library, todo.bucket
    assert_equal liste.id, todo.parent_id
    assert_equal "Tâches du collectif", JSON.parse(response.body)["meeting_action"]["todo_project"]
  end

  test "un membre qui a quitté le collectif ne range pas dans ses Tâches" do
    _library, liste = liste_du_collectif
    action = MeetingAction.find(creer_par_api!["meeting_action"]["id"])
    @lecteur.member.member_enrollments.find_by!(hub: @hub).update!(left_on: Date.current - 1, leave_reason: "demission")

    patch "#{base}/#{action.id}/todo", headers: @auth_lecteur, params: { todolist_recording_id: liste.id }
    assert_response :unprocessable_content
    assert_equal "project_off_limits", JSON.parse(response.body).dig("error", "code")
    assert_equal "Project", action.todo_recording.reload.bucket_type
  end

  test "un id de liste du collectif ne passe jamais pour une liste de projet" do
    _library, liste = liste_du_collectif
    action = MeetingAction.find(creer_par_api!["meeting_action"]["id"])

    patch "#{base}/#{action.id}/todo", headers: @auth_lecteur, params: { todolist_recording_id: liste.id, project_id: @project.id }
    assert_response :unprocessable_content
  end

  test "une action sans tâche en fait une dans une liste du collectif" do
    library, liste = liste_du_collectif
    nu = Project.create!(hub: @hub, name: "Sans outils", kind: "circle", creator: @orga, access: "all_access")
    calendrier = nu.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    rec = Recording.compose!(bucket: nu, creator: @orga, parent: calendrier,
                             recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Réunion nue")
    action = rec.recordable.meeting_actions.create!(body: "Réparer la brouette", created_by: @orga)

    post "/api/v1/recordings/#{rec.id}/meeting_actions/#{action.id}/promote",
         headers: @auth_lecteur, params: { todolist_recording_id: liste.id }
    assert_response :success
    todo = action.reload.todo_recording
    assert_equal library, todo.bucket
    assert_equal liste.id, todo.parent_id
  end

  test "la page de la réunion offre les listes du collectif avec leurs tâches ouvertes" do
    library, liste = liste_du_collectif
    TodoComposer.add!(liste, creator: @orga, attrs: { title: "Trier les outils" })
    get "/api/v1/my/meetings/#{@recording.id}", headers: @auth_lecteur
    assert_response :success
    cibles = JSON.parse(response.body).dig("meeting", "task_targets")
    assert_equal [ { "id" => liste.id, "title" => "Grange", "open_count" => 1 } ], cibles["collective_lists"]
    assert_equal library.todoset_recording_id, cibles["collective_todoset_id"]
  end

  test "DELETE d'une action met sa tâche à la corbeille" do
    action = MeetingAction.find(creer_par_api!["meeting_action"]["id"])
    todo_recording = action.todo_recording

    delete "#{base}/#{action.id}", headers: @auth_lecteur
    assert_response :no_content
    assert_equal "trashed", todo_recording.reload.status
  end

  # ── ISC-1059 — la spec OpenAPI documente la route neuve ────────────────────

  test "la route est documentée dans l'OpenAPI servi" do
    get "/api/v1/openapi", headers: @auth_lecteur
    assert_response :success
    spec = JSON.parse(response.body)
    chemin = spec.dig("paths", "/recordings/{recording_id}/meeting_actions/{id}/todo")
    assert chemin.present?, "la route neuve doit être documentée"
    assert chemin.key?("patch")
    assert_match(/project_id/, chemin.dig("patch", "summary"))
  end
end
