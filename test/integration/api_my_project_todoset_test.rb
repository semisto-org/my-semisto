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
    @projet, @todoset = projet("Verger", membre: true)
    sign_in_as @me
  end

  # Le décor est posé par un membre du projet, pas par la session de l'écran
  # (la garde d'écriture du modèle lit `Current.user`).
  def backstage(&) = Current.set(session: nil, user: @other_one, &)

  def projet(name, membre: false, hub: @hub, **attrs)
    backstage do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, **attrs)
      p.project_memberships.create!(user: @me) if membre
      p.project_memberships.create!(user: @other_one)
      [ p, p.install_tool!(kind: "todoset", name: "Tâches", creator: @other_one).root_recording ]
    end
  end

  def liste(title, parent: @todoset, projet: @projet)
    backstage { Recording.compose!(bucket: projet, creator: @other_one, parent: parent, recordable: Todolist.new, title: title) }
  end

  def groupe(title, list)
    backstage { Recording.compose!(bucket: @projet, creator: @other_one, parent: list, recordable: TodoGroup.new, title: title) }
  end

  def tache(container, title, completed: false, due_on: nil, projet: @projet)
    backstage do
      rec = Recording.compose!(bucket: projet, creator: @other_one, parent: container,
                               recordable: Todo.new(due_on: due_on), title: title)
      rec.recordable.complete!(by: @other_one) if completed
      rec
    end
  end

  def read(id = @projet.id)
    get "/api/v1/my/projects/#{id}/todoset"
    assert_response :success
    JSON.parse(response.body)["project_todoset"]
  end

  def ecrire(verb, path, body, hub: @hub)
    send(verb, path, params: body.to_json,
                        headers: { "Content-Type" => "application/json", "Origin" => ORIGIN, "X-Hub-Id" => hub.id.to_s })
  end

  def titres(tasks) = tasks.map { _1["title"] }

  test "membre : l'en-tête du projet, les listes dans l'ordre v1, groupes, accomplies à part" do
    spring = liste("Printemps")
    winter = liste("Hiver")
    resize = tache(spring, "Tailler les pommiers", due_on: Date.current - 2)
    TodoAssignment.create!(todo: resize.recordable, user: @other_one)
    tache(spring, "Pailler", completed: true)
    seedling = groupe("Semis", spring)
    tache(seedling, "Semer les fèves")
    tache(resize, "Affûter le sécateur") # une sous-tâche
    tache(winter, "Protéger les jeunes plants", completed: true)

    body = read
    assert_equal Date.current.iso8601, body["date"]
    p = body["projet"]
    assert_equal [ "Verger", @hub.id, false, false ], p.values_at("name", "hub_id", "read_only", "archived")

    t = body["todoset"]
    assert_equal @todoset.id, t["id"]
    assert_equal %w[Printemps Hiver], t["listes"].map { _1["title"] }
    l = t["listes"].first
    assert_equal [ "Tailler les pommiers" ], titres(l["taches"])
    assert_equal [ "Semis" ], l["groupes"].map { _1["title"] }
    assert_equal [ "Semer les fèves" ], titres(l["groupes"].first["taches"])
    assert_equal [ "Pailler" ], titres(l["terminees"])
    assert_not l["terminee"]
    assert t["listes"].last["terminee"], "une liste toute cochée est signalée comme en v1"

    row = l["taches"].first
    assert_equal (Date.current - 2).iso8601, row["due_on"]
    assert_equal [ @other_one.display_name ], row["assignees"].map { _1["name"] }
    assert_equal({ "total" => 1, "done" => 0 }, row["sous_taches"])
    assert row["completable"]
    assert_not row["completed"]
  end

  test "les tâches libres : absentes tant que rien n'est jeté, puis en tête" do
    assert_nil read["todoset"]["libres"]["list_id"]
    free = @todoset.loose_todolist!(creator: @other_one)
    tache(free, "Arroser")
    tache(free, "Commander le compost", completed: true)
    the_free = read["todoset"]["libres"]
    assert_equal free.id, the_free["list_id"]
    assert_equal [ "Arroser" ], titres(the_free["taches"])
    assert_equal [ "Commander le compost" ], titres(the_free["terminees"])
    assert_not_includes read["todoset"]["listes"].map { _1["id"] }, free.id, "la liste système n'est pas une liste"
  end

  test "l'en-tête porte les racines des onglets voisins, ouverts dans la v1" do
    messages, documents = backstage do
      [ @projet.install_tool!(kind: "message_board", name: "Messages", creator: @other_one).root_recording,
        @projet.install_tool!(kind: "vault", name: "Documents", creator: @other_one).root_recording ]
    end
    assert_equal({ "messages" => messages.id, "documents" => documents.id }, read["projet"]["outils"])
  end

  test "un projet sans outil Tâches répond avec un todoset nul" do
    @projet.tools.find_by(kind: "todoset").update!(enabled: false)
    assert_nil read["todoset"]
  end

  test "membre : cocher, décocher et ajouter passent par les portes existantes" do
    spring = liste("Printemps")
    resize = tache(spring, "Tailler")

    ecrire :patch, "/api/v1/recordings/#{resize.id}", { completed: true }
    assert_response :success
    assert resize.recordable.reload.completed?
    ecrire :patch, "/api/v1/recordings/#{resize.id}", { completed: false }
    assert_response :success
    assert_not resize.recordable.reload.completed?

    ecrire :post, "/api/v1/todolists/#{spring.id}/todos", { title: "Récolter" }
    assert_response :created
    assert_equal %w[Tailler Récolter], titres(read["todoset"]["listes"].first["taches"]), "la tâche naît en fin de liste"

    ecrire :post, "/api/v1/todosets/#{@todoset.id}/todos", { title: "Jeter une idée" }
    assert_response :created
    assert_equal [ "Jeter une idée" ], titres(read["todoset"]["libres"]["taches"])
  end

  test "projet sur invitation dont je ne suis pas membre : lecture seule, toute écriture refusée" do
    closed, todoset = projet("Pépinière", access: "invite_only")
    l = liste("Boutures", parent: todoset, projet: closed)
    t = tache(l, "Repiquer", projet: closed)

    body = read(closed.id)
    assert body["projet"]["read_only"]
    assert_equal [ "Repiquer" ], titres(body["todoset"]["listes"].first["taches"])

    ecrire :patch, "/api/v1/recordings/#{t.id}", { completed: true }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    assert_not t.recordable.reload.completed?

    ecrire :post, "/api/v1/todolists/#{l.id}/todos", { title: "Intrus" }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")

    ecrire :post, "/api/v1/todosets/#{todoset.id}/todos", { title: "Intrus" }
    assert_response :forbidden
    assert_equal 1, Recording.where(bucket: closed, recordable_type: "Todo").count
  end

  test "session Academy sur invitation dont je ne suis pas membre : introuvable" do
    session, = projet("Session fermée", kind: "academy", access: "invite_only")
    get "/api/v1/my/projects/#{session.id}/todoset"
    assert_response :not_found
  end

  test "un projet archivé s'écrit toujours, comme en v1 : la pastille seule" do
    spring = liste("Printemps")
    resize = tache(spring, "Tailler")
    backstage { @projet.update!(status: "archived") }
    body = read
    assert body["projet"]["archived"]
    assert_not body["projet"]["read_only"]

    ecrire :patch, "/api/v1/recordings/#{resize.id}", { completed: true }
    assert_response :success
    ecrire :post, "/api/v1/todolists/#{spring.id}/todos", { title: "Récolter" }
    assert_response :created
  end

  test "badges : commentaires, notes, récurrence ; accomplies dans l'ordre de la liste entière" do
    spring = liste("Printemps")
    seedling = groupe("Semis", spring)
    tache(seedling, "Semer", completed: true) # posée AVANT la tâche directe
    tache(spring, "Pailler", completed: true)
    note = tache(spring, "Noter")
    backstage do
      note.recordable.update!(notes: "<p>Voir le plan.</p>")
      2.times { Recording.compose!(bucket: @projet, creator: @other_one, parent: note, recordable: Comment.new, title: "Avis") }
      series_list = Todo.new(due_on: Date.current, **TodoSeries.recurrence_attributes(recurrence: "weekly", due_on: Date.current, recurrence_until: nil))
      rec = Recording.compose!(bucket: @projet, creator: @other_one, parent: spring, recordable: series_list, title: "Arroser")
      TodoSeries.new(rec.recordable).seed!
    end

    l = read["todoset"]["listes"].first
    assert_equal %w[Semer Pailler], titres(l["terminees"]), "position puis création, groupes compris, comme la v1"
    row = l["taches"].find { _1["title"] == "Noter" }
    assert_equal 2, row["commentaires"]
    assert row["notes"]
    assert_nil row["recurrence"]

    series_rows = l["taches"].select { _1["title"] == "Arroser" }
    series = series_rows.find { _1.dig("recurrence", "role") == "series" }
    occurrence = series_rows.find { _1.dig("recurrence", "role") == "instance" }
    assert series && occurrence, "la série et son occurrence sont listées"
    assert_not series["completable"]
    assert series.dig("recurrence", "label").present?
    assert_equal series["id"], occurrence.dig("recurrence", "series_id")
    assert occurrence["completable"]
  end

  test "le dépli des listes terminées est la préférence retenue par l'écran v1" do
    assert_not read["todoset"]["listes_terminees_affichees"]
    @me.remember_view_preference!("todoset:#{@todoset.id}:completed_lists", "1")
    assert read["todoset"]["listes_terminees_affichees"]
  end

  test "retenir « Afficher les listes terminées » : écrit la clé de l'écran v1, par personne, et se relit" do
    key = "todoset:#{@todoset.id}:completed_lists"
    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", { listes_terminees_affichees: true }
    assert_response :success
    assert_equal({ "id" => @todoset.id, "listes_terminees_affichees" => true }, JSON.parse(response.body)["project_todoset"])
    assert_equal "1", @me.reload.view_preference(key)
    assert read["todoset"]["listes_terminees_affichees"]
    assert_nil @other_one.reload.view_preference(key), "le choix est celui de la personne"

    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", { listes_terminees_affichees: false }
    assert_response :success
    assert_equal "0", @me.reload.view_preference(key)
    assert_not read["todoset"]["listes_terminees_affichees"]
  end

  test "retenir « Afficher les listes terminées » : un lecteur le peut, une valeur étrangère est refusée" do
    closed, todoset = projet("Pépinière", access: "invite_only")
    ecrire :patch, "/api/v1/my/projects/#{closed.id}/todoset", { listes_terminees_affichees: true }
    assert_response :success
    assert_equal "1", @me.reload.view_preference("todoset:#{todoset.id}:completed_lists")

    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", { listes_terminees_affichees: "peut-être" }
    assert_response :unprocessable_content
    assert_equal "invalid_value", JSON.parse(response.body).dig("error", "code")
    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", {}
    assert_response :unprocessable_content
  end

  test "retenir « Afficher les listes terminées » : session Academy fermée, projet inconnu, outil éteint : 404 ; sans session : 401" do
    session, todoset = projet("Session fermée", kind: "academy", access: "invite_only")
    ecrire :patch, "/api/v1/my/projects/#{session.id}/todoset", { listes_terminees_affichees: true }
    assert_response :not_found
    assert_nil @me.reload.view_preference("todoset:#{todoset.id}:completed_lists")

    ecrire :patch, "/api/v1/my/projects/0/todoset", { listes_terminees_affichees: true }
    assert_response :not_found

    @hub.disable_tool!("todoset")
    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", { listes_terminees_affichees: true }
    assert_response :not_found

    delete session_path
    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", { listes_terminees_affichees: true }
    assert_response :unauthorized
  end

  test "retenir « Afficher les listes terminées » : refusé en prise d'identité" do
    admin = User.create!(email_address: "admin.exemple@exemple.org", password: "password", superadmin: true)
    Membership.create!(user: admin, hub: @hub, role: "admin")
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @me.id, hub_id: @hub.id }
    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", { listes_terminees_affichees: true }
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    assert_nil @me.reload.view_preference("todoset:#{@todoset.id}:completed_lists")
  end

  test "un gabarit ouvert à tous se lit, comme en v1" do
    template, = projet("Gabarit", access: "all_access", is_template: true)
    read(template.id)
  end

  test "un lecteur qui ouvre l'onglet laisse sa visite, comme todosets#show" do
    closed, todoset = projet("Pépinière", access: "invite_only")
    assert_difference -> { RecordingVisit.where(user: @me, recording: todoset).count }, 1 do
      assert read(closed.id)["projet"]["read_only"]
    end
  end

  test "destinations : les autres projets où j'écris, jamais celui-ci, jamais un projet fermé" do
    open, = projet("Potager", membre: true)
    projet("Fermé") # je n'en suis pas membre
    names = read["todoset"]["destinations"].map { _1["name"] }
    assert_includes names, "Potager"
    assert_not_includes names, "Verger", "le projet de départ n'est pas une destination"
    assert_not_includes names, "Fermé"
    assert_equal open.id, read["todoset"]["destinations"].find { _1["name"] == "Potager" }["id"]
  end

  test "destinations : vides pour un lecteur" do
    closed, = projet("Pépinière", access: "invite_only")
    assert_equal [], read(closed.id)["todoset"]["destinations"]
  end

  test "déplacer l'outil vers une destination offerte, puis les groupes et l'ordre des listes passent par leurs portes" do
    a = liste("Printemps")
    b = liste("Hiver")
    ecrire :post, "/api/v1/todolists/#{a.id}/todo_groups", { title: "Semis" }
    assert_response :created
    ecrire :patch, "/api/v1/todosets/#{@todoset.id}/todolists/reorder", { order: [ { id: b.id, position: 1 }, { id: a.id, position: 2 } ] }
    assert_response :no_content
    assert_equal %w[Hiver Printemps], titres(read["todoset"]["listes"])
    target, = projet("Potager", membre: true)
    assert_includes read["todoset"]["destinations"].map { _1["id"] }, target.id
    ecrire :post, "/api/v1/todosets/#{@todoset.id}/move", { target_project_id: target.id }
    assert_response :success
    assert_empty read["todoset"]["listes"]
  end

  test "un jeton sans le scope projecto est refusé" do
    delete session_path
    token = ApiToken.create!(user: @me, hub: @hub, name: "Planto seul", scopes: %w[planto])
    get "/api/v1/my/projects/#{@projet.id}/todoset", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "un outil Tâches éteint dans le hub répond avec un todoset nul" do
    @hub.disable_tool!("todoset")
    assert_nil read["todoset"]
  end

  test "cocher une tâche d'un autre de mes hubs sous le X-Hub-Id du mien : introuvable" do
    elsewhere, todoset = projet("Cat", hub: hubs(:catalunya), membre: true)
    t = tache(liste("Là-bas", parent: todoset, projet: elsewhere), "Tailler", projet: elsewhere)
    ecrire :patch, "/api/v1/recordings/#{t.id}", { completed: true }
    assert_response :not_found
    assert_not t.recordable.reload.completed?
  end

  test "un projet d'un hub dont je ne suis pas membre : introuvable, et on n'y écrit pas" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    project_elsewhere, todoset = projet("Ailleurs", hub: elsewhere, membre: true, access: "all_access")
    l = liste("Là-bas", parent: todoset, projet: project_elsewhere)

    get "/api/v1/my/projects/#{project_elsewhere.id}/todoset"
    assert_response :not_found

    ecrire :post, "/api/v1/todolists/#{l.id}/todos", { title: "Intrus" }, hub: elsewhere
    assert_response :unprocessable_content # hub_required : je n'en suis pas membre
    ecrire :post, "/api/v1/todolists/#{l.id}/todos", { title: "Intrus" }
    assert_response :not_found
  end

  test "un projet inconnu : introuvable" do
    get "/api/v1/my/projects/0/todoset"
    assert_response :not_found
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/projects/#{@projet.id}/todoset"
    assert_response :unauthorized
  end

  # ── Racines d'outil, 2/3 : le « Filtrer… », « Me notifier… » et les gestes groupés de la v1 ──────────────────────

  def read_filter(q, id = @projet.id)
    get "/api/v1/my/projects/#{id}/todoset", params: { q: q }
    assert_response :success
    JSON.parse(response.body)["project_todoset"]
  end

  test "?q= : le titre des tâches, les accents ignorés ; une liste sans correspondance disparaît" do
    spring = liste("Printemps")
    winter = liste("Hiver")
    tache(spring, "Pailler les buttes")
    tache(spring, "Tailler les pommiers")
    tache(winter, "Protéger les jeunes plants")

    body = read_filter("paillé").dig("todoset")
    assert_equal "paillé", body["filtre"]
    assert_equal [ "Printemps" ], titres(body["listes"])
    assert_equal [ "Pailler les buttes" ], titres(body["listes"].first["taches"])
  end

  test "?q= : une liste trouvée par son titre reste entière, ses groupes aussi" do
    spring = liste("Printemps")
    seedling = groupe("Semis", spring)
    tache(spring, "Pailler les buttes")
    tache(seedling, "Semer les fèves")
    liste("Hiver")

    body = read_filter("printemps")["todoset"]
    assert_equal [ "Printemps" ], titres(body["listes"])
    assert_equal [ "Pailler les buttes" ], titres(body["listes"].first["taches"])
    assert_equal [ "Semer les fèves" ], titres(body["listes"].first["groupes"].first["taches"])
  end

  test "?q= : un groupe sans tâche retenue n'est pas montré, les accomplies sont filtrées aussi" do
    spring = liste("Printemps")
    seedling = groupe("Semis", spring)
    tache(seedling, "Semer les fèves")
    tache(spring, "Pailler les buttes")
    tache(spring, "Pailler la serre", completed: true)

    filtered_list = read_filter("paill")["todoset"]["listes"].first
    assert_equal [], filtered_list["groupes"]
    assert_equal [ "Pailler les buttes" ], titres(filtered_list["taches"])
    assert_equal [ "Pailler la serre" ], titres(filtered_list["terminees"])
  end

  test "?q= : sans correspondance, aucune liste ; vide, absent ou forgé en tableau, c'est l'écran entier" do
    spring = liste("Printemps")
    tache(spring, "Pailler les buttes")

    body = read_filter("zzzz")["todoset"]
    assert_equal [], body["listes"]
    assert_equal [], body["libres"]["taches"]

    [ "   ", "" ].each do |empty|
      body = read_filter(empty)["todoset"]
      assert_nil body["filtre"]
      assert_equal [ "Printemps" ], titres(body["listes"])
    end
    get "/api/v1/my/projects/#{@projet.id}/todoset", params: { q: [ "x" ] }
    assert_response :success
    assert_nil JSON.parse(response.body).dig("project_todoset", "todoset", "filtre")
  end

  test "?q= : les tâches libres sont filtrées aussi" do
    ecrire :post, "/api/v1/todosets/#{@todoset.id}/todos", { title: "Appeler la commune" }
    ecrire :post, "/api/v1/todosets/#{@todoset.id}/todos", { title: "Commander le bois" }
    assert_equal [ "Appeler la commune" ], titres(read_filter("commune")["todoset"]["libres"]["taches"])
  end

  test "abonne : mon abonnement à l'outil (POST puis DELETE /recordings/:id/subscription)" do
    assert_equal false, read["todoset"]["abonne"]
    ecrire :post, "/api/v1/recordings/#{@todoset.id}/subscription", {}
    assert_response :success
    assert_equal true, read["todoset"]["abonne"]
    ecrire :delete, "/api/v1/recordings/#{@todoset.id}/subscription", {}
    assert_response :success
    assert_equal false, read["todoset"]["abonne"]
  end

  test "personnes et cibles : pour qui écrit, les membres à assigner et les listes et groupes où ranger un lot" do
    spring = liste("Printemps")
    seedling = groupe("Semis", spring)
    liste("Hiver")

    body = read["todoset"]
    assert_includes body["personnes"].map { _1["id"] }, @me.id
    assert_equal [ [ "Printemps", nil ], [ "Semis", "Printemps" ], [ "Hiver", nil ] ].sort,
                 body["cibles"].map { [ _1["title"], _1["liste"] ] }.sort
    assert_includes body["cibles"].map { _1["id"] }, seedling.id
  end

  test "personnes et cibles : vides pour un lecteur (projet sur invitation dont je ne suis pas membre)" do
    closed, todoset = projet("Pépinière", access: "invite_only")
    liste("Boutures", parent: todoset, projet: closed)

    body = read(closed.id)["todoset"]
    assert_equal [], body["personnes"]
    assert_equal [], body["cibles"]
  end
end
