require "test_helper"

# v2, « Tout » (GET /api/v1/my/everything et /my/everything/{screen}), d'après
# la v1 « La totale » (/everything, #772). Ce que ce banc gèle :
# - le lanceur : quatre écrans, avec les titres et sous-titres de la v1 ;
# - chaque écran : ses types (InboxForward avec les messages, Answer avec les
#   commentaires, Card avec les tâches, CloudLink avec les fichiers), du plus
#   récent au plus ancien, 50 au plus ;
# - l'isolation : ni un autre hub, ni un projet sur invitation dont je ne suis
#   pas membre, ni la corbeille ; la même liste que l'écran v1 ;
# - le filtre par personne, borné aux personnes du hub ;
# - le contenant, l'état d'une tâche, l'extrait, le lien (React ou v1) ;
# - sans `projecto` : 403 ; sans session : 401.
class ApiMyEverythingTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @me
    post switch_hub_path(@hub)
    @project = project("Verger des Sources")
  end

  def project(name, members: [ @me ], hub: @hub, access: "all_access")
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: access)
      ([ @other_one ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p
    end
  end

  def tool(project, kind) = Current.set(user: @other_one, hub: project.hub) { project.install_tool!(kind: kind, creator: @other_one).root_recording }

  def element(project, parent, recordable, title, by: @me, il_y_a: 1.hour)
    Current.set(user: by, hub: project.hub) do
      Recording.compose!(bucket: project, creator: by, parent: parent, recordable: recordable, title: title).tap do |r|
        r.update_columns(created_at: il_y_a.ago)
      end
    end
  end

  def screen(key, **params)
    get "/api/v1/my/everything/#{key}", params: params
    assert_response :success
    JSON.parse(response.body)["everything_screen"]
  end

  def titles_of(e) = e["items"].map { |i| i["title"] }

  test "le lanceur : les quatre écrans de la v1, titres et sous-titres" do
    get "/api/v1/my/everything"
    assert_response :success
    screens = JSON.parse(response.body).dig("everything", "screens")
    assert_equal %w[messages files tasks comments], screens.map { |e| e["key"] }
    assert_equal "Tous les messages", screens.first["title"]
    assert_equal I18n.t("everything.screens.tasks.subtitle"), screens[2]["subtitle"]
  end

  test "les tâches et les cartes, du plus récent au plus ancien, avec leur contenant, leur état et leur lien" do
    todoset = tool(@project, "todoset")
    list = element(@project, todoset, Todolist.new, "Préparer le verger", il_y_a: 3.hours)
    done = element(@project, list, Todo.new(completed: true, completed_at: 2.hours.ago), "Commander les greffons", il_y_a: 2.hours)
    table = tool(@project, "card_table")
    column = table.children.where(recordable_type: "CardColumn").first
    card = element(@project, column, Card.new, "Réparer la serre", il_y_a: 1.hour)

    e = screen("tasks")
    assert_equal [ "Réparer la serre", "Commander les greffons" ], titles_of(e)
    task = e["items"].find { |i| i["id"] == done.id }
    assert_equal true, task["completed"]
    assert_equal "Préparer le verger", task["holder"]
    assert_equal({ "id" => @project.id, "name" => "Verger des Sources" }, task["project"])
    assert_equal({ "app" => "/projects/#{@project.id}/todos/#{done.id}" }, task["link"])
    assert_equal "Tâche", task["type_label"]
    c = e["items"].find { |i| i["id"] == card.id }
    assert_equal false, c["completed"]
    assert_equal column.title, c["holder"]
    assert_equal({ "app" => "/projects/#{@project.id}/cards/#{card.id}" }, c["link"])
    assert_equal 50, e["limit"]
  end

  test "une tâche dit ses assignés, son échéance, ses commentaires et ses sous-tâches" do
    todoset = tool(@project, "todoset")
    list = element(@project, todoset, Todolist.new, "Liste")
    task = element(@project, list, Todo.new(due_on: Date.new(2026, 12, 24)), "Planter les haies")
    task.recordable.assignees << @other_one
    element(@project, task, Todo.new(completed: true, completed_at: 1.hour.ago), "Creuser")
    element(@project, task, Todo.new, "Pailler")
    element(@project, task, Comment.new(body: "<p>Le 24, c'est bon ?</p>"), nil)

    t = screen("tasks")["items"].find { |i| i["id"] == task.id }
    assert_equal [ @other_one.full_name ], t["assignees"].map { |a| a["name"] }
    assert_equal "2026-12-24", t["due_on"]
    assert_equal 1, t["comments_count"]
    assert_equal({ "total" => 2, "done" => 1 }, t["subtasks"])
  end

  test "la sous-tâche d'une carte, et le commentaire qui la vise, s'ouvrent dans la v1 : la page React n'en a pas" do
    table = tool(@project, "card_table")
    column = table.children.where(recordable_type: "CardColumn").first
    card = element(@project, column, Card.new, "Réparer la serre", il_y_a: 3.hours)
    subtask = element(@project, card, Todo.new, "Changer la vitre", il_y_a: 2.hours)
    comment = element(@project, subtask, Comment.new(body: "<p>Vitre commandée.</p>"), nil, il_y_a: 1.hour)

    s = screen("tasks")["items"].find { |i| i["id"] == subtask.id }
    assert_equal({ "v1" => "/open/recording/#{subtask.id}" }, s["link"])
    c = screen("comments")["items"].find { |i| i["id"] == comment.id }
    assert_equal({ "v1" => "/open/recording/#{subtask.id}" }, c["link"])
  end

  test "un message dit sa catégorie et ses commentaires" do
    table = tool(@project, "message_board")
    message = element(@project, table, Message.new(body: "<p>Samedi</p>", category: "Annonce"), "Plantation", il_y_a: 2.hours)
    element(@project, message, Comment.new(body: "<p>J'y serai.</p>"), nil)
    m = screen("messages")["items"].find { |i| i["id"] == message.id }
    assert_equal "Annonce", m["category"]
    assert_equal 1, m["comments_count"]
  end

  test "les messages avec les emails transférés, l'extrait et la page React du message" do
    table = tool(@project, "message_board")
    message = element(@project, table, Message.new(body: "<p>On plante samedi au verger.</p>"), "Plantation")
    e = screen("messages")
    m = e["items"].find { |i| i["id"] == message.id }
    assert_equal "On plante samedi au verger.", m["excerpt"]
    assert_equal({ "app" => "/projects/#{@project.id}/messages/#{message.id}" }, m["link"])
    assert_nil m["holder"], "un message sous son tableau : la racine ne s'annonce pas"
  end

  test "les fichiers : documents, fichiers envoyés et liens cloud" do
    vault = tool(@project, "vault")
    link = element(@project, vault, CloudLink.new(url: "https://drive.exemple.org/x", service: "other"), "Tableur des arrosages")
    e = screen("files")
    l = e["items"].find { |i| i["id"] == link.id }
    assert_equal({ "app" => "/projects/#{@project.id}/documents/link/#{link.id}" }, l["link"])
  end

  test "un commentaire mène à ce qu'il commente et en dit le nom" do
    table = tool(@project, "message_board")
    message = element(@project, table, Message.new(body: "<p>Samedi</p>"), "Plantation", il_y_a: 2.hours)
    comment = element(@project, message, Comment.new(body: "<p>J'apporte les bêches.</p>"), nil, il_y_a: 1.hour)
    e = screen("comments")
    c = e["items"].find { |i| i["id"] == comment.id }
    assert_equal "J'apporte les bêches.", c["excerpt"]
    assert_equal "Plantation", c["holder"]
    assert_equal({ "app" => "/projects/#{@project.id}/messages/#{message.id}" }, c["link"])
  end

  test "rien d'un autre hub, d'un projet fermé, de la corbeille : la même liste que l'écran v1" do
    todoset = tool(@project, "todoset")
    list = element(@project, todoset, Todolist.new, "Liste")
    element(@project, list, Todo.new, "Visible")
    discarded = element(@project, list, Todo.new, "À la corbeille")
    discarded.update!(status: "trashed")
    closed = project("Cercle fermé", members: [], access: "invite_only")
    element(closed, element(closed, tool(closed, "todoset"), Todolist.new, "L", by: @other_one), Todo.new, "Fermée", by: @other_one)
    elsewhere = project("Ailleurs", hub: hubs(:catalunya))
    element(elsewhere, element(elsewhere, tool(elsewhere, "todoset"), Todolist.new, "L"), Todo.new, "Catalane")

    assert_equal [ "Visible" ], titles_of(screen("tasks"))
    get everything_tasks_path(ancienne: 1)
    assert_match "Visible", response.body
    assert_no_match "Fermée", response.body
  end

  test "le filtre par personne : les éléments de cette personne, et seulement une personne du hub" do
    todoset = tool(@project, "todoset")
    list = element(@project, todoset, Todolist.new, "Liste")
    element(@project, list, Todo.new, "La mienne")
    element(@project, list, Todo.new, "La sienne", by: @other_one)

    e = screen("tasks", person_id: @other_one.id)
    assert_equal [ "La sienne" ], titles_of(e)
    assert_equal @other_one.id, e["person_id"]
    assert_includes e["people"].map { |p| p["id"] }, @other_one.id

    foreign = User.create!(email_address: "personne@exemple.org", password: "password", first_name: "Personne")
    e = screen("tasks", person_id: foreign.id)
    assert_nil e["person_id"], "une personne hors du hub n'est jamais retenue"
    assert_equal 2, e["items"].size
    assert_not_includes e["people"].map { |p| p["id"] }, foreign.id
  end

  test "un person_id en tableau ou en hash est ignoré, sans erreur, dans l'API comme dans l'écran v1" do
    todoset = tool(@project, "todoset")
    list = element(@project, todoset, Todolist.new, "Liste")
    element(@project, list, Todo.new, "La sienne", by: @other_one)
    [ "person_id[]=#{@other_one.id}", "person_id[x]=#{@other_one.id}" ].each do |query|
      get "/api/v1/my/everything/tasks?#{query}"
      assert_response :success, query
      assert_nil JSON.parse(response.body).dig("everything_screen", "person_id")
      get "/everything/tasks?ancienne=1&#{query}"
      assert_response :success, query
      assert_match "La sienne", response.body
    end
  end

  test "50 éléments au plus par écran" do
    table = tool(@project, "message_board")
    51.times { |n| element(@project, table, Message.new(body: "x"), "M#{n}", il_y_a: (n + 1).minutes) }
    e = screen("messages")
    assert_equal 50, e["items"].size
    assert_equal "M0", e["items"].first["title"]
  end

  test "un écran inconnu : 404 ; un jeton sans projecto : 403 ; sans session : 401" do
    get "/api/v1/my/everything/events"
    assert_response :not_found
    assert_equal "not_found", JSON.parse(response.body).dig("error", "code"), "un 404 JSON, pas la page du routeur"
    token = ApiToken.create!(user: @me, hub: @hub, name: "sans-projecto", scopes: %w[academio])
    get "/api/v1/my/everything/tasks", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    delete session_path
    get "/api/v1/my/everything"
    assert_response :unauthorized
  end
end
