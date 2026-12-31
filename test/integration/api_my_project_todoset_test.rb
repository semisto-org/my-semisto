require "test_helper"

# v2, l'onglet « Tâches » d'un projet (GET /api/v1/my/projects/:id/todoset) et
# les gestes qu'il emprunte aux portes existantes (cocher : PATCH
# /recordings/:id ; ajouter : POST /todolists/:id/todos et /todosets/:id/todos).
# Ce que ce banc gèle :
# - la matière de l'écran v1 : tâches libres, listes dans l'ordre v1, groupes,
#   accomplies à part, liste terminée signalée, assignés, échéance, sous-tâches ;
# - qui lit : membre, lecteur d'un projet sur invitation (lecture seule), jamais
#   une session Academy fermée, jamais un autre hub, jamais sans session ;
# - qui écrit : le membre, jamais le lecteur (403 read_only_project).
class ApiMyProjectTodosetTest < ActionDispatch::IntegrationTest
  ORIGIN = "http://www.example.com".freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, écrit partout
    @project, @todoset = project("Verger", member: true)
    sign_in_as @me
  end

  # Le décor est posé par un membre du projet, pas par la session de l'écran
  # (la garde d'écriture du modèle lit `Current.user`).
  def backstage(&) = Current.set(session: nil, user: @other_one, &)

  def project(name, member: false, hub: @hub, **attrs)
    backstage do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, **attrs)
      p.project_memberships.create!(user: @me) if member
      p.project_memberships.create!(user: @other_one)
      [ p, p.install_tool!(kind: "todoset", name: "Tâches", creator: @other_one).root_recording ]
    end
  end

  def list(title, parent: @todoset, project: @project)
    backstage { Recording.compose!(bucket: project, creator: @other_one, parent: parent, recordable: Todolist.new, title: title) }
  end

  def group(title, list)
    backstage { Recording.compose!(bucket: @project, creator: @other_one, parent: list, recordable: TodoGroup.new, title: title) }
  end

  def task(container, title, completed: false, due_on: nil, project: @project)
    backstage do
      rec = Recording.compose!(bucket: project, creator: @other_one, parent: container,
                               recordable: Todo.new(due_on: due_on), title: title)
      rec.recordable.complete!(by: @other_one) if completed
      rec
    end
  end

  def read(id = @project.id)
    get "/api/v1/my/projects/#{id}/todoset"
    assert_response :success
    JSON.parse(response.body)["project_todoset"]
  end

  def write(verb, path, body, hub: @hub)
    send(verb, path, params: body.to_json,
                        headers: { "Content-Type" => "application/json", "Origin" => ORIGIN, "X-Hub-Id" => hub.id.to_s })
  end

  def titles_of(tasks) = tasks.map { _1["title"] }

  test "membre : l'en-tête du projet, les listes dans l'ordre v1, groupes, accomplies à part" do
    spring = list("Printemps")
    winter = list("Hiver")
    resize = task(spring, "Tailler les pommiers", due_on: Date.current - 2)
    TodoAssignment.create!(todo: resize.recordable, user: @other_one)
    task(spring, "Pailler", completed: true)
    seedling = group("Semis", spring)
    task(seedling, "Semer les fèves")
    task(resize, "Affûter le sécateur") # une sous-tâche
    task(winter, "Protéger les jeunes plants", completed: true)

    body = read
    assert_equal Date.current.iso8601, body["date"]
    p = body["project"]
    assert_equal [ "Verger", @hub.id, false, false ], p.values_at("name", "hub_id", "read_only", "archived")

    t = body["todoset"]
    assert_equal @todoset.id, t["id"]
    assert_equal %w[Printemps Hiver], t["lists"].map { _1["title"] }
    l = t["lists"].first
    assert_equal [ "Tailler les pommiers" ], titles_of(l["tasks"])
    assert_equal [ "Semis" ], l["groups"].map { _1["title"] }
    assert_equal [ "Semer les fèves" ], titles_of(l["groups"].first["tasks"])
    assert_equal [ "Pailler" ], titles_of(l["completed"])
    assert_not l["finished"]
    assert t["lists"].last["finished"], "une liste toute cochée est signalée comme en v1"

    row = l["tasks"].first
    assert_equal (Date.current - 2).iso8601, row["due_on"]
    assert_equal [ @other_one.display_name ], row["assignees"].map { _1["name"] }
    assert_equal({ "total" => 1, "done" => 0 }, row["subtasks"])
    assert row["completable"]
    assert_not row["completed"]
  end

  test "les tâches libres : absentes tant que rien n'est jeté, puis en tête" do
    assert_nil read["todoset"]["free"]["list_id"]
    free = @todoset.loose_todolist!(creator: @other_one)
    task(free, "Arroser")
    task(free, "Commander le compost", completed: true)
    the_free = read["todoset"]["free"]
    assert_equal free.id, the_free["list_id"]
    assert_equal [ "Arroser" ], titles_of(the_free["tasks"])
    assert_equal [ "Commander le compost" ], titles_of(the_free["completed"])
    assert_not_includes read["todoset"]["lists"].map { _1["id"] }, free.id, "la liste système n'est pas une liste"
  end

  test "l'en-tête porte les racines des onglets voisins, ouverts dans la v1" do
    messages, documents = backstage do
      [ @project.install_tool!(kind: "message_board", name: "Messages", creator: @other_one).root_recording,
        @project.install_tool!(kind: "vault", name: "Documents", creator: @other_one).root_recording ]
    end
    assert_equal({ "messages" => messages.id, "documents" => documents.id }, read["project"]["tools"])
  end

  test "un projet sans outil Tâches répond avec un todoset nul" do
    @project.tools.find_by(kind: "todoset").update!(enabled: false)
    assert_nil read["todoset"]
  end

  test "membre : cocher, décocher et ajouter passent par les portes existantes" do
    spring = list("Printemps")
    resize = task(spring, "Tailler")

    write :patch, "/api/v1/recordings/#{resize.id}", { completed: true }
    assert_response :success
    assert resize.recordable.reload.completed?
    write :patch, "/api/v1/recordings/#{resize.id}", { completed: false }
    assert_response :success
    assert_not resize.recordable.reload.completed?

    write :post, "/api/v1/todolists/#{spring.id}/todos", { title: "Récolter" }
    assert_response :created
    assert_equal %w[Tailler Récolter], titles_of(read["todoset"]["lists"].first["tasks"]), "la tâche naît en fin de liste"

    write :post, "/api/v1/todosets/#{@todoset.id}/todos", { title: "Jeter une idée" }
    assert_response :created
    assert_equal [ "Jeter une idée" ], titles_of(read["todoset"]["free"]["tasks"])
  end

  test "projet sur invitation dont je ne suis pas membre : lecture seule, toute écriture refusée" do
    closed, todoset = project("Pépinière", access: "invite_only")
    l = list("Boutures", parent: todoset, project: closed)
    t = task(l, "Repiquer", project: closed)

    body = read(closed.id)
    assert body["project"]["read_only"]
    assert_equal [ "Repiquer" ], titles_of(body["todoset"]["lists"].first["tasks"])

    write :patch, "/api/v1/recordings/#{t.id}", { completed: true }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    assert_not t.recordable.reload.completed?

    write :post, "/api/v1/todolists/#{l.id}/todos", { title: "Intrus" }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")

    write :post, "/api/v1/todosets/#{todoset.id}/todos", { title: "Intrus" }
    assert_response :forbidden
    assert_equal 1, Recording.where(bucket: closed, recordable_type: "Todo").count
  end

  test "session Academy sur invitation dont je ne suis pas membre : introuvable" do
    session, = project("Session fermée", kind: "academy", access: "invite_only")
    get "/api/v1/my/projects/#{session.id}/todoset"
    assert_response :not_found
  end

  test "un projet archivé s'écrit toujours, comme en v1 : la pastille seule" do
    spring = list("Printemps")
    resize = task(spring, "Tailler")
    backstage { @project.update!(status: "archived") }
    body = read
    assert body["project"]["archived"]
    assert_not body["project"]["read_only"]

    write :patch, "/api/v1/recordings/#{resize.id}", { completed: true }
    assert_response :success
    write :post, "/api/v1/todolists/#{spring.id}/todos", { title: "Récolter" }
    assert_response :created
  end

  test "badges : commentaires, notes, récurrence ; accomplies dans l'ordre de la liste entière" do
    spring = list("Printemps")
    seedling = group("Semis", spring)
    task(seedling, "Semer", completed: true) # posée AVANT la tâche directe
    task(spring, "Pailler", completed: true)
    note = task(spring, "Noter")
    backstage do
      note.recordable.update!(notes: "<p>Voir le plan.</p>")
      2.times { Recording.compose!(bucket: @project, creator: @other_one, parent: note, recordable: Comment.new, title: "Avis") }
      series_list = Todo.new(due_on: Date.current, **TodoSeries.recurrence_attributes(recurrence: "weekly", due_on: Date.current, recurrence_until: nil))
      rec = Recording.compose!(bucket: @project, creator: @other_one, parent: spring, recordable: series_list, title: "Arroser")
      TodoSeries.new(rec.recordable).seed!
    end

    l = read["todoset"]["lists"].first
    assert_equal %w[Semer Pailler], titles_of(l["completed"]), "position puis création, groupes compris, comme la v1"
    row = l["tasks"].find { _1["title"] == "Noter" }
    assert_equal 2, row["comments"]
    assert row["notes"]
    assert_nil row["recurrence"]

    series_rows = l["tasks"].select { _1["title"] == "Arroser" }
    series = series_rows.find { _1.dig("recurrence", "role") == "series" }
    occurrence = series_rows.find { _1.dig("recurrence", "role") == "instance" }
    assert series && occurrence, "la série et son occurrence sont listées"
    assert_not series["completable"]
    assert series.dig("recurrence", "label").present?
    assert_equal series["id"], occurrence.dig("recurrence", "series_id")
    assert occurrence["completable"]
  end

  test "le dépli des listes terminées est la préférence retenue par l'écran v1" do
    assert_not read["todoset"]["shown_finished_lists"]
    @me.remember_view_preference!("todoset:#{@todoset.id}:completed_lists", "1")
    assert read["todoset"]["shown_finished_lists"]
  end

  test "retenir « Afficher les listes terminées » : écrit la clé de l'écran v1, par personne, et se relit" do
    key = "todoset:#{@todoset.id}:completed_lists"
    write :patch, "/api/v1/my/projects/#{@project.id}/todoset", { shown_finished_lists: true }
    assert_response :success
    assert_equal({ "id" => @todoset.id, "shown_finished_lists" => true }, JSON.parse(response.body)["project_todoset"])
    assert_equal "1", @me.reload.view_preference(key)
    assert read["todoset"]["shown_finished_lists"]
    assert_nil @other_one.reload.view_preference(key), "le choix est celui de la personne"

    write :patch, "/api/v1/my/projects/#{@project.id}/todoset", { shown_finished_lists: false }
    assert_response :success
    assert_equal "0", @me.reload.view_preference(key)
    assert_not read["todoset"]["shown_finished_lists"]
  end

  test "retenir « Afficher les listes terminées » : un lecteur le peut, une valeur étrangère est refusée" do
    closed, todoset = project("Pépinière", access: "invite_only")
    write :patch, "/api/v1/my/projects/#{closed.id}/todoset", { shown_finished_lists: true }
    assert_response :success
    assert_equal "1", @me.reload.view_preference("todoset:#{todoset.id}:completed_lists")

    write :patch, "/api/v1/my/projects/#{@project.id}/todoset", { shown_finished_lists: "peut-être" }
    assert_response :unprocessable_content
    assert_equal "invalid_value", JSON.parse(response.body).dig("error", "code")
    write :patch, "/api/v1/my/projects/#{@project.id}/todoset", {}
    assert_response :unprocessable_content
  end

  test "retenir « Afficher les listes terminées » : session Academy fermée, projet inconnu, outil éteint : 404 ; sans session : 401" do
    session, todoset = project("Session fermée", kind: "academy", access: "invite_only")
    write :patch, "/api/v1/my/projects/#{session.id}/todoset", { shown_finished_lists: true }
    assert_response :not_found
    assert_nil @me.reload.view_preference("todoset:#{todoset.id}:completed_lists")

    write :patch, "/api/v1/my/projects/0/todoset", { shown_finished_lists: true }
    assert_response :not_found

    @hub.disable_tool!("todoset")
    write :patch, "/api/v1/my/projects/#{@project.id}/todoset", { shown_finished_lists: true }
    assert_response :not_found

    delete session_path
    write :patch, "/api/v1/my/projects/#{@project.id}/todoset", { shown_finished_lists: true }
    assert_response :unauthorized
  end

  test "retenir « Afficher les listes terminées » : refusé en prise d'identité" do
    admin = User.create!(email_address: "admin.exemple@exemple.org", password: "password", superadmin: true)
    Membership.create!(user: admin, hub: @hub, role: "admin")
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @me.id, hub_id: @hub.id }
    write :patch, "/api/v1/my/projects/#{@project.id}/todoset", { shown_finished_lists: true }
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    assert_nil @me.reload.view_preference("todoset:#{@todoset.id}:completed_lists")
  end

  test "un gabarit ouvert à tous se lit, comme en v1" do
    template, = project("Gabarit", access: "all_access", is_template: true)
    read(template.id)
  end

  test "un lecteur qui ouvre l'onglet laisse sa visite, comme todosets#show" do
    closed, todoset = project("Pépinière", access: "invite_only")
    assert_difference -> { RecordingVisit.where(user: @me, recording: todoset).count }, 1 do
      assert read(closed.id)["project"]["read_only"]
    end
  end

  test "destinations : les autres projets où j'écris, jamais celui-ci, jamais un projet fermé" do
    open, = project("Potager", member: true)
    project("Fermé") # je n'en suis pas membre
    names = read["todoset"]["destinations"].map { _1["name"] }
    assert_includes names, "Potager"
    assert_not_includes names, "Verger", "le projet de départ n'est pas une destination"
    assert_not_includes names, "Fermé"
    assert_equal open.id, read["todoset"]["destinations"].find { _1["name"] == "Potager" }["id"]
  end

  test "destinations : vides pour un lecteur" do
    closed, = project("Pépinière", access: "invite_only")
    assert_equal [], read(closed.id)["todoset"]["destinations"]
  end

  test "déplacer l'outil vers une destination offerte, puis les groupes et l'ordre des listes passent par leurs portes" do
    a = list("Printemps")
    b = list("Hiver")
    write :post, "/api/v1/todolists/#{a.id}/todo_groups", { title: "Semis" }
    assert_response :created
    write :patch, "/api/v1/todosets/#{@todoset.id}/todolists/reorder", { order: [ { id: b.id, position: 1 }, { id: a.id, position: 2 } ] }
    assert_response :no_content
    assert_equal %w[Hiver Printemps], titles_of(read["todoset"]["lists"])
    target, = project("Potager", member: true)
    assert_includes read["todoset"]["destinations"].map { _1["id"] }, target.id
    write :post, "/api/v1/todosets/#{@todoset.id}/move", { target_project_id: target.id }
    assert_response :success
    assert_empty read["todoset"]["lists"]
  end

  test "un jeton sans le scope projecto est refusé" do
    delete session_path
    token = ApiToken.create!(user: @me, hub: @hub, name: "Planto seul", scopes: %w[planto])
    get "/api/v1/my/projects/#{@project.id}/todoset", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "un outil Tâches éteint dans le hub répond avec un todoset nul" do
    @hub.disable_tool!("todoset")
    assert_nil read["todoset"]
  end

  test "cocher une tâche d'un autre de mes hubs sous le X-Hub-Id du mien : introuvable" do
    elsewhere, todoset = project("Cat", hub: hubs(:catalunya), member: true)
    t = task(list("Là-bas", parent: todoset, project: elsewhere), "Tailler", project: elsewhere)
    write :patch, "/api/v1/recordings/#{t.id}", { completed: true }
    assert_response :not_found
    assert_not t.recordable.reload.completed?
  end

  test "un projet d'un hub dont je ne suis pas membre : introuvable, et on n'y écrit pas" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    project_elsewhere, todoset = project("Ailleurs", hub: elsewhere, member: true, access: "all_access")
    l = list("Là-bas", parent: todoset, project: project_elsewhere)

    get "/api/v1/my/projects/#{project_elsewhere.id}/todoset"
    assert_response :not_found

    write :post, "/api/v1/todolists/#{l.id}/todos", { title: "Intrus" }, hub: elsewhere
    assert_response :unprocessable_content # hub_required : je n'en suis pas membre
    write :post, "/api/v1/todolists/#{l.id}/todos", { title: "Intrus" }
    assert_response :not_found
  end

  test "un projet inconnu : introuvable" do
    get "/api/v1/my/projects/0/todoset"
    assert_response :not_found
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/projects/#{@project.id}/todoset"
    assert_response :unauthorized
  end

  # ── Racines d'outil, 2/3 : le « Filtrer… », « Me notifier… » et les gestes groupés de la v1 ──────────────────────

  def read_filter(q, id = @project.id)
    get "/api/v1/my/projects/#{id}/todoset", params: { q: q }
    assert_response :success
    JSON.parse(response.body)["project_todoset"]
  end

  test "?q= : le titre des tâches, les accents ignorés ; une liste sans correspondance disparaît" do
    spring = list("Printemps")
    winter = list("Hiver")
    task(spring, "Pailler les buttes")
    task(spring, "Tailler les pommiers")
    task(winter, "Protéger les jeunes plants")

    body = read_filter("paillé").dig("todoset")
    assert_equal "paillé", body["filter"]
    assert_equal [ "Printemps" ], titles_of(body["lists"])
    assert_equal [ "Pailler les buttes" ], titles_of(body["lists"].first["tasks"])
  end

  test "?q= : une liste trouvée par son titre reste entière, ses groupes aussi" do
    spring = list("Printemps")
    seedling = group("Semis", spring)
    task(spring, "Pailler les buttes")
    task(seedling, "Semer les fèves")
    list("Hiver")

    body = read_filter("printemps")["todoset"]
    assert_equal [ "Printemps" ], titles_of(body["lists"])
    assert_equal [ "Pailler les buttes" ], titles_of(body["lists"].first["tasks"])
    assert_equal [ "Semer les fèves" ], titles_of(body["lists"].first["groups"].first["tasks"])
  end

  test "?q= : un groupe sans tâche retenue n'est pas montré, les accomplies sont filtrées aussi" do
    spring = list("Printemps")
    seedling = group("Semis", spring)
    task(seedling, "Semer les fèves")
    task(spring, "Pailler les buttes")
    task(spring, "Pailler la serre", completed: true)

    filtered_list = read_filter("paill")["todoset"]["lists"].first
    assert_equal [], filtered_list["groups"]
    assert_equal [ "Pailler les buttes" ], titles_of(filtered_list["tasks"])
    assert_equal [ "Pailler la serre" ], titles_of(filtered_list["completed"])
  end

  test "?q= : sans correspondance, aucune liste ; vide, absent ou forgé en tableau, c'est l'écran entier" do
    spring = list("Printemps")
    task(spring, "Pailler les buttes")

    body = read_filter("zzzz")["todoset"]
    assert_equal [], body["lists"]
    assert_equal [], body["free"]["tasks"]

    [ "   ", "" ].each do |empty|
      body = read_filter(empty)["todoset"]
      assert_nil body["filter"]
      assert_equal [ "Printemps" ], titles_of(body["lists"])
    end
    get "/api/v1/my/projects/#{@project.id}/todoset", params: { q: [ "x" ] }
    assert_response :success
    assert_nil JSON.parse(response.body).dig("project_todoset", "todoset", "filter")
  end

  test "?q= : les tâches libres sont filtrées aussi" do
    write :post, "/api/v1/todosets/#{@todoset.id}/todos", { title: "Appeler la commune" }
    write :post, "/api/v1/todosets/#{@todoset.id}/todos", { title: "Commander le bois" }
    assert_equal [ "Appeler la commune" ], titles_of(read_filter("commune")["todoset"]["free"]["tasks"])
  end

  test "abonne : mon abonnement à l'outil (POST puis DELETE /recordings/:id/subscription)" do
    assert_equal false, read["todoset"]["subscriber"]
    write :post, "/api/v1/recordings/#{@todoset.id}/subscription", {}
    assert_response :success
    assert_equal true, read["todoset"]["subscriber"]
    write :delete, "/api/v1/recordings/#{@todoset.id}/subscription", {}
    assert_response :success
    assert_equal false, read["todoset"]["subscriber"]
  end

  test "personnes et cibles : pour qui écrit, les membres à assigner et les listes et groupes où ranger un lot" do
    spring = list("Printemps")
    seedling = group("Semis", spring)
    list("Hiver")

    body = read["todoset"]
    assert_includes body["people"].map { _1["id"] }, @me.id
    assert_equal [ [ "Printemps", nil ], [ "Semis", "Printemps" ], [ "Hiver", nil ] ].sort,
                 body["targets"].map { [ _1["title"], _1["list"] ] }.sort
    assert_includes body["targets"].map { _1["id"] }, seedling.id
  end

  test "personnes et cibles : vides pour un lecteur (projet sur invitation dont je ne suis pas membre)" do
    closed, todoset = project("Pépinière", access: "invite_only")
    list("Boutures", parent: todoset, project: closed)

    body = read(closed.id)["todoset"]
    assert_equal [], body["people"]
    assert_equal [], body["targets"]
  end
end
