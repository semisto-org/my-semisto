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
    memberships(:one_wallonie).update!(role: "member") # un admin du hub, lui, écrit partout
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

  test "un projet archivé se lit en lecture seule" do
    @projet.update!(status: "archived")
    corps = lire
    assert corps["projet"]["archived"]
    assert corps["projet"]["read_only"]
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
