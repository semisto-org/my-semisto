require "test_helper"

# v2 « Mes tâches » (GET /api/v1/my/tasks, /completed, /delegated). Ce que ce
# banc gèle :
# - les ouvertes = assignées + « ma journée » (prioritaire), et mes rappels ;
# - une tâche cochée quitte les ouvertes et arrive dans les terminées ;
# - « assignées par moi » : groupées par la personne à qui JE l'ai confiée ;
# - la liste système « Tâches libres » ne donne pas de nom de liste ;
# - rien d'un hub dont je ne suis pas membre ;
# - cocher depuis l'app web passe par le geste de la spine, avec le hub de la ligne.
class ApiMyTasksTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @projet.project_memberships.create!(user: @autre)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @moi).root_recording
    @liste = Recording.compose!(bucket: @projet, creator: @moi, parent: @todoset, recordable: Todolist.new, title: "Chantier")
    sign_in_as @moi
  end

  def lire(path = "")
    get "/api/v1/my/tasks#{path}"
    assert_response :success
    JSON.parse(response.body)["my_tasks"]
  end

  def tache(title, pour: @moi, due_on: nil, liste: @liste)
    r = Recording.compose!(bucket: @projet, creator: @moi, parent: liste, recordable: Todo.new(due_on: due_on), title: title)
    TodoAssignment.create!(todo: r.recordable, user: pour, assigner: @moi) if pour
    r
  end

  test "ouvertes : assignées, ma journée marquée prioritaire, rappels, nom de liste" do
    tache("Tailler", due_on: Date.current)
    chosen = tache("Choisie", pour: nil)
    UpNextItem.toggle!(user: @moi, recording: chosen)
    PersonalReminder.create!(user: @moi, hub: @hub, title: "Appeler la pépinière")

    body = lire
    tasks = body["taches"].index_by { _1["title"] }
    assert_equal "Chantier", tasks["Tailler"]["list"]
    assert_not tasks["Tailler"]["prioritaire"]
    assert tasks["Choisie"]["prioritaire"], "ma journée, même sans m'être assignée"
    assert tasks["Tailler"]["completable"]
    assert_equal [ "Appeler la pépinière" ], body["rappels"].map { _1["title"] }
    assert_equal @hub.id, tasks["Tailler"]["hub_id"]
  end

  test "une tâche cochée quitte les ouvertes et arrive dans les terminées" do
    r = tache("Greffer")
    r.recordable.complete!(by: @moi)
    assert_not_includes lire["taches"].map { _1["id"] }, r.id
    assert_includes lire("/completed")["taches"].map { _1["id"] }, r.id
  end

  test "assignées par moi : groupées par personne" do
    tache("Arroser", pour: @autre)
    groups = lire("/delegated")["groupes"]
    assert_equal [ @autre.id ], groups.map { _1.dig("person", "id") }
    assert_equal [ "Arroser" ], groups.first["taches"].map { _1["title"] }
  end

  # v2 : une tâche de l'outil Tâches s'ouvre sur sa page React ; une sous-tâche
  # de carte garde la page v1.
  test "in_todoset dit si la tâche vit sous l'outil Tâches du projet" do
    tache("Dans la liste")
    card = Recording.compose!(bucket: @projet, creator: @moi, recordable: Card.new, title: "Carte")
    tache("Sur la carte", liste: card)
    tasks = lire["taches"].index_by { _1["title"] }
    assert tasks["Dans la liste"]["in_todoset"]
    assert_equal false, tasks["Sur la carte"]["in_todoset"]
  end

  test "une tâche libre n'a pas de nom de liste" do
    free = @todoset.loose_todolist!(creator: @moi)
    tache("Sans liste", liste: free)
    row = lire["taches"].find { _1["title"] == "Sans liste" }
    assert_nil row["list"]
  end

  test "rien d'un hub dont je ne suis pas membre" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @autre, role: "admin")
    Current.set(user: @autre, hub: elsewhere) do
      project = Project.create!(hub: elsewhere, name: "Ailleurs", kind: "circle", creator: @autre)
      project.project_memberships.create!(user: @autre)
      todoset = project.install_tool!(kind: "todoset", name: "À faire", creator: @autre).root_recording
      list = Recording.compose!(bucket: project, creator: @autre, parent: todoset, recordable: Todolist.new, title: "L")
      r = Recording.compose!(bucket: project, creator: @autre, parent: list, recordable: Todo.new, title: "Pas pour moi")
      r.recordable.assignees << @moi
    end
    PersonalReminder.create!(user: @moi, hub: elsewhere, title: "Rappel d'ailleurs")

    body = lire
    assert_not_includes body["taches"].map { _1["title"] }, "Pas pour moi"
    assert_not_includes body["rappels"].map { _1["title"] }, "Rappel d'ailleurs"
    assert_not_includes body["hubs"].map { _1["id"] }, elsewhere.id
  end

  test "assignées par moi : les terminées récemment, par personne" do
    done = tache("Semer", pour: @autre)
    done.recordable.complete!(by: @autre)
    tache("Biner", pour: @autre)
    body = lire("/delegated")
    assert_equal [ "Biner" ], body["groupes"].first["taches"].map { _1["title"] }
    finished = body["terminees"]
    assert_equal [ @autre.id ], finished.map { _1.dig("person", "id") }
    assert_equal [ "Semer" ], finished.first["taches"].map { _1["title"] }
    assert finished.first["taches"].first["completed_at"].present?
  end

  test "cocher depuis l'app web : geste de la spine, hub de la ligne, même origine" do
    r = tache("Pailler")
    patch "/api/v1/recordings/#{r.id}", params: { completed: true }.to_json,
          headers: { "Content-Type" => "application/json", "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert r.recordable.reload.completed?
  end

  test "cocher un rappel depuis l'app web, comme l'écran le fait" do
    reminder = PersonalReminder.create!(user: @moi, hub: @hub, title: "Appeler")
    patch "/api/v1/my/reminders/#{reminder.id}", params: { personal_reminder: { completed: true } }.to_json,
          headers: { "Content-Type" => "application/json", "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert reminder.reload.completed?
  end

  test "mettre une tâche dans ma journée puis l'en retirer" do
    r = tache("Semer")
    headers = { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    post "/api/v1/recordings/#{r.id}/up_next", headers: headers
    assert_response :created
    assert lire["taches"].find { _1["id"] == r.id }["prioritaire"]
    delete "/api/v1/recordings/#{r.id}/up_next", headers: headers
    assert_response :success
    assert_not lire["taches"].find { _1["id"] == r.id }["prioritaire"]
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/tasks"
    assert_response :unauthorized
  end
end
