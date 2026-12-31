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
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    @project.project_memberships.create!(user: @other_one)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @me).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @me, parent: @todoset, recordable: Todolist.new, title: "Chantier")
    sign_in_as @me
  end

  def read(path = "")
    get "/api/v1/my/tasks#{path}"
    assert_response :success
    JSON.parse(response.body)["my_tasks"]
  end

  def task(title, for_record: @me, due_on: nil, list: @selected_list)
    r = Recording.compose!(bucket: @project, creator: @me, parent: list, recordable: Todo.new(due_on: due_on), title: title)
    TodoAssignment.create!(todo: r.recordable, user: for_record, assigner: @me) if for_record
    r
  end

  test "ouvertes : assignées, ma journée marquée prioritaire, rappels, nom de liste" do
    task("Tailler", due_on: Date.current)
    chosen = task("Choisie", for_record: nil)
    UpNextItem.toggle!(user: @me, recording: chosen)
    PersonalReminder.create!(user: @me, hub: @hub, title: "Appeler la pépinière")

    body = read
    tasks = body["tasks"].index_by { _1["title"] }
    assert_equal "Chantier", tasks["Tailler"]["list"]
    assert_not tasks["Tailler"]["priority"]
    assert tasks["Choisie"]["priority"], "ma journée, même sans m'être assignée"
    assert tasks["Tailler"]["completable"]
    assert_equal [ "Appeler la pépinière" ], body["reminders"].map { _1["title"] }
    assert_equal @hub.id, tasks["Tailler"]["hub_id"]
  end

  test "une tâche cochée quitte les ouvertes et arrive dans les terminées" do
    r = task("Greffer")
    r.recordable.complete!(by: @me)
    assert_not_includes read["tasks"].map { _1["id"] }, r.id
    assert_includes read("/completed")["tasks"].map { _1["id"] }, r.id
  end

  test "assignées par moi : groupées par personne" do
    task("Arroser", for_record: @other_one)
    groups = read("/delegated")["groups"]
    assert_equal [ @other_one.id ], groups.map { _1.dig("person", "id") }
    assert_equal [ "Arroser" ], groups.first["tasks"].map { _1["title"] }
  end

  # v2 : une tâche de l'outil Tâches s'ouvre sur sa page React ; une sous-tâche
  # de carte garde la page v1.
  test "in_todoset dit si la tâche vit sous l'outil Tâches du projet" do
    task("Dans la liste")
    card = Recording.compose!(bucket: @project, creator: @me, recordable: Card.new, title: "Carte")
    task("Sur la carte", list: card)
    tasks = read["tasks"].index_by { _1["title"] }
    assert tasks["Dans la liste"]["in_todoset"]
    assert_equal false, tasks["Sur la carte"]["in_todoset"]
  end

  test "une tâche libre n'a pas de nom de liste" do
    free = @todoset.loose_todolist!(creator: @me)
    task("Sans liste", list: free)
    row = read["tasks"].find { _1["title"] == "Sans liste" }
    assert_nil row["list"]
  end

  test "rien d'un hub dont je ne suis pas membre" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    Current.set(user: @other_one, hub: elsewhere) do
      project = Project.create!(hub: elsewhere, name: "Ailleurs", kind: "circle", creator: @other_one)
      project.project_memberships.create!(user: @other_one)
      todoset = project.install_tool!(kind: "todoset", name: "À faire", creator: @other_one).root_recording
      list = Recording.compose!(bucket: project, creator: @other_one, parent: todoset, recordable: Todolist.new, title: "L")
      r = Recording.compose!(bucket: project, creator: @other_one, parent: list, recordable: Todo.new, title: "Pas pour moi")
      r.recordable.assignees << @me
    end
    PersonalReminder.create!(user: @me, hub: elsewhere, title: "Rappel d'ailleurs")

    body = read
    assert_not_includes body["tasks"].map { _1["title"] }, "Pas pour moi"
    assert_not_includes body["reminders"].map { _1["title"] }, "Rappel d'ailleurs"
    assert_not_includes body["hubs"].map { _1["id"] }, elsewhere.id
  end

  test "assignées par moi : les terminées récemment, par personne" do
    done = task("Semer", for_record: @other_one)
    done.recordable.complete!(by: @other_one)
    task("Biner", for_record: @other_one)
    body = read("/delegated")
    assert_equal [ "Biner" ], body["groups"].first["tasks"].map { _1["title"] }
    finished = body["completed"]
    assert_equal [ @other_one.id ], finished.map { _1.dig("person", "id") }
    assert_equal [ "Semer" ], finished.first["tasks"].map { _1["title"] }
    assert finished.first["tasks"].first["completed_at"].present?
  end

  test "cocher depuis l'app web : geste de la spine, hub de la ligne, même origine" do
    r = task("Pailler")
    patch "/api/v1/recordings/#{r.id}", params: { completed: true }.to_json,
          headers: { "Content-Type" => "application/json", "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert r.recordable.reload.completed?
  end

  test "cocher un rappel depuis l'app web, comme l'écran le fait" do
    reminder = PersonalReminder.create!(user: @me, hub: @hub, title: "Appeler")
    patch "/api/v1/my/reminders/#{reminder.id}", params: { personal_reminder: { completed: true } }.to_json,
          headers: { "Content-Type" => "application/json", "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert reminder.reload.completed?
  end

  test "mettre une tâche dans ma journée puis l'en retirer" do
    r = task("Semer")
    headers = { "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    post "/api/v1/recordings/#{r.id}/up_next", headers: headers
    assert_response :created
    assert read["tasks"].find { _1["id"] == r.id }["priority"]
    delete "/api/v1/recordings/#{r.id}/up_next", headers: headers
    assert_response :success
    assert_not read["tasks"].find { _1["id"] == r.id }["priority"]
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/tasks"
    assert_response :unauthorized
  end
end
