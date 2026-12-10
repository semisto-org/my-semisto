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
  ORIGINE = "http://www.example.com".freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, écrit partout
    @projet, @todoset = projet("Verger", membre: true)
    sign_in_as @moi
  end

  # Le décor est posé par un membre du projet, pas par la session de l'écran
  # (la garde d'écriture du modèle lit `Current.user`).
  def en_coulisse(&) = Current.set(session: nil, user: @autre, &)

  def projet(nom, membre: false, hub: @hub, **attrs)
    en_coulisse do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, **attrs)
      p.project_memberships.create!(user: @moi) if membre
      p.project_memberships.create!(user: @autre)
      [ p, p.install_tool!(kind: "todoset", name: "Tâches", creator: @autre).root_recording ]
    end
  end

  def liste(titre, parent: @todoset, projet: @projet)
    en_coulisse { Recording.compose!(bucket: projet, creator: @autre, parent: parent, recordable: Todolist.new, title: titre) }
  end

  def groupe(titre, liste)
    en_coulisse { Recording.compose!(bucket: @projet, creator: @autre, parent: liste, recordable: TodoGroup.new, title: titre) }
  end

  def tache(conteneur, titre, completed: false, due_on: nil, projet: @projet)
    en_coulisse do
      rec = Recording.compose!(bucket: projet, creator: @autre, parent: conteneur,
                               recordable: Todo.new(due_on: due_on), title: titre)
      rec.recordable.complete!(by: @autre) if completed
      rec
    end
  end

  def lire(id = @projet.id)
    get "/api/v1/my/projects/#{id}/todoset"
    assert_response :success
    JSON.parse(response.body)["project_todoset"]
  end

  def ecrire(verbe, chemin, corps, hub: @hub)
    send(verbe, chemin, params: corps.to_json,
                        headers: { "Content-Type" => "application/json", "Origin" => ORIGINE, "X-Hub-Id" => hub.id.to_s })
  end

  def titres(taches) = taches.map { _1["title"] }

  test "membre : l'en-tête du projet, les listes dans l'ordre v1, groupes, accomplies à part" do
    printemps = liste("Printemps")
    hiver = liste("Hiver")
    tailler = tache(printemps, "Tailler les pommiers", due_on: Date.current - 2)
    TodoAssignment.create!(todo: tailler.recordable, user: @autre)
    tache(printemps, "Pailler", completed: true)
    semis = groupe("Semis", printemps)
    tache(semis, "Semer les fèves")
    tache(tailler, "Affûter le sécateur") # une sous-tâche
    tache(hiver, "Protéger les jeunes plants", completed: true)

    corps = lire
    assert_equal Date.current.iso8601, corps["date"]
    p = corps["projet"]
    assert_equal [ "Verger", @hub.id, false, false ], p.values_at("name", "hub_id", "read_only", "archived")

    t = corps["todoset"]
    assert_equal @todoset.id, t["id"]
    assert_equal %w[Printemps Hiver], t["listes"].map { _1["title"] }
    l = t["listes"].first
    assert_equal [ "Tailler les pommiers" ], titres(l["taches"])
    assert_equal [ "Semis" ], l["groupes"].map { _1["title"] }
    assert_equal [ "Semer les fèves" ], titres(l["groupes"].first["taches"])
    assert_equal [ "Pailler" ], titres(l["terminees"])
    assert_not l["terminee"]
    assert t["listes"].last["terminee"], "une liste toute cochée est signalée comme en v1"

    ligne = l["taches"].first
    assert_equal (Date.current - 2).iso8601, ligne["due_on"]
    assert_equal [ @autre.display_name ], ligne["assignees"].map { _1["name"] }
    assert_equal({ "total" => 1, "done" => 0 }, ligne["sous_taches"])
    assert ligne["completable"]
    assert_not ligne["completed"]
  end

  test "les tâches libres : absentes tant que rien n'est jeté, puis en tête" do
    assert_nil lire["todoset"]["libres"]["list_id"]
    libre = @todoset.loose_todolist!(creator: @autre)
    tache(libre, "Arroser")
    tache(libre, "Commander le compost", completed: true)
    libres = lire["todoset"]["libres"]
    assert_equal libre.id, libres["list_id"]
    assert_equal [ "Arroser" ], titres(libres["taches"])
    assert_equal [ "Commander le compost" ], titres(libres["terminees"])
    assert_not_includes lire["todoset"]["listes"].map { _1["id"] }, libre.id, "la liste système n'est pas une liste"
  end

  test "l'en-tête porte les racines des onglets voisins, ouverts dans la v1" do
    messages, documents = en_coulisse do
      [ @projet.install_tool!(kind: "message_board", name: "Messages", creator: @autre).root_recording,
        @projet.install_tool!(kind: "vault", name: "Documents", creator: @autre).root_recording ]
    end
    assert_equal({ "messages" => messages.id, "documents" => documents.id }, lire["projet"]["outils"])
  end

  test "un projet sans outil Tâches répond avec un todoset nul" do
    @projet.tools.find_by(kind: "todoset").update!(enabled: false)
    assert_nil lire["todoset"]
  end

  test "membre : cocher, décocher et ajouter passent par les portes existantes" do
    printemps = liste("Printemps")
    tailler = tache(printemps, "Tailler")

    ecrire :patch, "/api/v1/recordings/#{tailler.id}", { completed: true }
    assert_response :success
    assert tailler.recordable.reload.completed?
    ecrire :patch, "/api/v1/recordings/#{tailler.id}", { completed: false }
    assert_response :success
    assert_not tailler.recordable.reload.completed?

    ecrire :post, "/api/v1/todolists/#{printemps.id}/todos", { title: "Récolter" }
    assert_response :created
    assert_equal %w[Tailler Récolter], titres(lire["todoset"]["listes"].first["taches"]), "la tâche naît en fin de liste"

    ecrire :post, "/api/v1/todosets/#{@todoset.id}/todos", { title: "Jeter une idée" }
    assert_response :created
    assert_equal [ "Jeter une idée" ], titres(lire["todoset"]["libres"]["taches"])
  end

  test "projet sur invitation dont je ne suis pas membre : lecture seule, toute écriture refusée" do
    ferme, todoset = projet("Pépinière", access: "invite_only")
    l = liste("Boutures", parent: todoset, projet: ferme)
    t = tache(l, "Repiquer", projet: ferme)

    corps = lire(ferme.id)
    assert corps["projet"]["read_only"]
    assert_equal [ "Repiquer" ], titres(corps["todoset"]["listes"].first["taches"])

    ecrire :patch, "/api/v1/recordings/#{t.id}", { completed: true }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    assert_not t.recordable.reload.completed?

    ecrire :post, "/api/v1/todolists/#{l.id}/todos", { title: "Intrus" }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")

    ecrire :post, "/api/v1/todosets/#{todoset.id}/todos", { title: "Intrus" }
    assert_response :forbidden
    assert_equal 1, Recording.where(bucket: ferme, recordable_type: "Todo").count
  end

  test "session Academy sur invitation dont je ne suis pas membre : introuvable" do
    session, = projet("Session fermée", kind: "academy", access: "invite_only")
    get "/api/v1/my/projects/#{session.id}/todoset"
    assert_response :not_found
  end

  test "un projet archivé s'écrit toujours, comme en v1 : la pastille seule" do
    printemps = liste("Printemps")
    tailler = tache(printemps, "Tailler")
    en_coulisse { @projet.update!(status: "archived") }
    corps = lire
    assert corps["projet"]["archived"]
    assert_not corps["projet"]["read_only"]

    ecrire :patch, "/api/v1/recordings/#{tailler.id}", { completed: true }
    assert_response :success
    ecrire :post, "/api/v1/todolists/#{printemps.id}/todos", { title: "Récolter" }
    assert_response :created
  end

  test "badges : commentaires, notes, récurrence ; accomplies dans l'ordre de la liste entière" do
    printemps = liste("Printemps")
    semis = groupe("Semis", printemps)
    tache(semis, "Semer", completed: true) # posée AVANT la tâche directe
    tache(printemps, "Pailler", completed: true)
    noter = tache(printemps, "Noter")
    en_coulisse do
      noter.recordable.update!(notes: "<p>Voir le plan.</p>")
      2.times { Recording.compose!(bucket: @projet, creator: @autre, parent: noter, recordable: Comment.new, title: "Avis") }
      serie = Todo.new(due_on: Date.current, **TodoSeries.recurrence_attributes(recurrence: "weekly", due_on: Date.current, recurrence_until: nil))
      rec = Recording.compose!(bucket: @projet, creator: @autre, parent: printemps, recordable: serie, title: "Arroser")
      TodoSeries.new(rec.recordable).seed!
    end

    l = lire["todoset"]["listes"].first
    assert_equal %w[Semer Pailler], titres(l["terminees"]), "position puis création, groupes compris, comme la v1"
    ligne = l["taches"].find { _1["title"] == "Noter" }
    assert_equal 2, ligne["commentaires"]
    assert ligne["notes"]
    assert_nil ligne["recurrence"]

    lignes_serie = l["taches"].select { _1["title"] == "Arroser" }
    serie = lignes_serie.find { _1.dig("recurrence", "role") == "series" }
    occurrence = lignes_serie.find { _1.dig("recurrence", "role") == "instance" }
    assert serie && occurrence, "la série et son occurrence sont listées"
    assert_not serie["completable"]
    assert serie.dig("recurrence", "label").present?
    assert_equal serie["id"], occurrence.dig("recurrence", "series_id")
    assert occurrence["completable"]
  end

  test "le dépli des listes terminées est la préférence retenue par l'écran v1" do
    assert_not lire["todoset"]["listes_terminees_affichees"]
    @moi.remember_view_preference!("todoset:#{@todoset.id}:completed_lists", "1")
    assert lire["todoset"]["listes_terminees_affichees"]
  end

  test "retenir « Afficher les listes terminées » : écrit la clé de l'écran v1, par personne, et se relit" do
    cle = "todoset:#{@todoset.id}:completed_lists"
    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", { listes_terminees_affichees: true }
    assert_response :success
    assert_equal({ "id" => @todoset.id, "listes_terminees_affichees" => true }, JSON.parse(response.body)["project_todoset"])
    assert_equal "1", @moi.reload.view_preference(cle)
    assert lire["todoset"]["listes_terminees_affichees"]
    assert_nil @autre.reload.view_preference(cle), "le choix est celui de la personne"

    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", { listes_terminees_affichees: false }
    assert_response :success
    assert_equal "0", @moi.reload.view_preference(cle)
    assert_not lire["todoset"]["listes_terminees_affichees"]
  end

  test "retenir « Afficher les listes terminées » : un lecteur le peut, une valeur étrangère est refusée" do
    ferme, todoset = projet("Pépinière", access: "invite_only")
    ecrire :patch, "/api/v1/my/projects/#{ferme.id}/todoset", { listes_terminees_affichees: true }
    assert_response :success
    assert_equal "1", @moi.reload.view_preference("todoset:#{todoset.id}:completed_lists")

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
    assert_nil @moi.reload.view_preference("todoset:#{todoset.id}:completed_lists")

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
    post network_impersonations_path, params: { user_id: @moi.id, hub_id: @hub.id }
    ecrire :patch, "/api/v1/my/projects/#{@projet.id}/todoset", { listes_terminees_affichees: true }
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    assert_nil @moi.reload.view_preference("todoset:#{@todoset.id}:completed_lists")
  end

  test "un gabarit ouvert à tous se lit, comme en v1" do
    gabarit, = projet("Gabarit", access: "all_access", is_template: true)
    lire(gabarit.id)
  end

  test "un lecteur qui ouvre l'onglet laisse sa visite, comme todosets#show" do
    ferme, todoset = projet("Pépinière", access: "invite_only")
    assert_difference -> { RecordingVisit.where(user: @moi, recording: todoset).count }, 1 do
      assert lire(ferme.id)["projet"]["read_only"]
    end
  end

  test "destinations : les autres projets où j'écris, jamais celui-ci, jamais un projet fermé" do
    ouvert, = projet("Potager", membre: true)
    projet("Fermé") # je n'en suis pas membre
    noms = lire["todoset"]["destinations"].map { _1["name"] }
    assert_includes noms, "Potager"
    assert_not_includes noms, "Verger", "le projet de départ n'est pas une destination"
    assert_not_includes noms, "Fermé"
    assert_equal ouvert.id, lire["todoset"]["destinations"].find { _1["name"] == "Potager" }["id"]
  end

  test "destinations : vides pour un lecteur" do
    ferme, = projet("Pépinière", access: "invite_only")
    assert_equal [], lire(ferme.id)["todoset"]["destinations"]
  end

  test "déplacer l'outil vers une destination offerte, puis les groupes et l'ordre des listes passent par leurs portes" do
    a = liste("Printemps")
    b = liste("Hiver")
    ecrire :post, "/api/v1/todolists/#{a.id}/todo_groups", { title: "Semis" }
    assert_response :created
    ecrire :patch, "/api/v1/todosets/#{@todoset.id}/todolists/reorder", { order: [ { id: b.id, position: 1 }, { id: a.id, position: 2 } ] }
    assert_response :no_content
    assert_equal %w[Hiver Printemps], titres(lire["todoset"]["listes"])
    cible, = projet("Potager", membre: true)
    assert_includes lire["todoset"]["destinations"].map { _1["id"] }, cible.id
    ecrire :post, "/api/v1/todosets/#{@todoset.id}/move", { target_project_id: cible.id }
    assert_response :success
    assert_empty lire["todoset"]["listes"]
  end

  test "un jeton sans le scope projecto est refusé" do
    delete session_path
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "Planto seul", scopes: %w[planto])
    get "/api/v1/my/projects/#{@projet.id}/todoset", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "un outil Tâches éteint dans le hub répond avec un todoset nul" do
    @hub.disable_tool!("todoset")
    assert_nil lire["todoset"]
  end

  test "cocher une tâche d'un autre de mes hubs sous le X-Hub-Id du mien : introuvable" do
    ailleurs, todoset = projet("Cat", hub: hubs(:catalunya), membre: true)
    t = tache(liste("Là-bas", parent: todoset, projet: ailleurs), "Tailler", projet: ailleurs)
    ecrire :patch, "/api/v1/recordings/#{t.id}", { completed: true }
    assert_response :not_found
    assert_not t.recordable.reload.completed?
  end

  test "un projet d'un hub dont je ne suis pas membre : introuvable, et on n'y écrit pas" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    projet_ailleurs, todoset = projet("Ailleurs", hub: ailleurs, membre: true, access: "all_access")
    l = liste("Là-bas", parent: todoset, projet: projet_ailleurs)

    get "/api/v1/my/projects/#{projet_ailleurs.id}/todoset"
    assert_response :not_found

    ecrire :post, "/api/v1/todolists/#{l.id}/todos", { title: "Intrus" }, hub: ailleurs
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
end
