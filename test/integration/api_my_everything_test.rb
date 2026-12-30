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
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @moi
    post switch_hub_path(@hub)
    @projet = projet("Verger des Sources")
  end

  def projet(nom, membres: [ @moi ], hub: @hub, access: "all_access")
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: access)
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p
    end
  end

  def outil(projet, kind) = Current.set(user: @autre, hub: projet.hub) { projet.install_tool!(kind: kind, creator: @autre).root_recording }

  def element(projet, parent, recordable, titre, par: @moi, il_y_a: 1.hour)
    Current.set(user: par, hub: projet.hub) do
      Recording.compose!(bucket: projet, creator: par, parent: parent, recordable: recordable, title: titre).tap do |r|
        r.update_columns(created_at: il_y_a.ago)
      end
    end
  end

  def ecran(cle, **params)
    get "/api/v1/my/everything/#{cle}", params: params
    assert_response :success
    JSON.parse(response.body)["everything_screen"]
  end

  def titres(e) = e["items"].map { |i| i["title"] }

  test "le lanceur : les quatre écrans de la v1, titres et sous-titres" do
    get "/api/v1/my/everything"
    assert_response :success
    ecrans = JSON.parse(response.body).dig("everything", "screens")
    assert_equal %w[messages files tasks comments], ecrans.map { |e| e["key"] }
    assert_equal "Tous les messages", ecrans.first["title"]
    assert_equal I18n.t("everything.screens.tasks.subtitle"), ecrans[2]["subtitle"]
  end

  test "les tâches et les cartes, du plus récent au plus ancien, avec leur contenant, leur état et leur lien" do
    todoset = outil(@projet, "todoset")
    liste = element(@projet, todoset, Todolist.new, "Préparer le verger", il_y_a: 3.hours)
    faite = element(@projet, liste, Todo.new(completed: true, completed_at: 2.hours.ago), "Commander les greffons", il_y_a: 2.hours)
    table = outil(@projet, "card_table")
    colonne = table.children.where(recordable_type: "CardColumn").first
    carte = element(@projet, colonne, Card.new, "Réparer la serre", il_y_a: 1.hour)

    e = ecran("tasks")
    assert_equal [ "Réparer la serre", "Commander les greffons" ], titres(e)
    tache = e["items"].find { |i| i["id"] == faite.id }
    assert_equal true, tache["completed"]
    assert_equal "Préparer le verger", tache["holder"]
    assert_equal({ "id" => @projet.id, "name" => "Verger des Sources" }, tache["project"])
    assert_equal({ "app" => "/projects/#{@projet.id}/todos/#{faite.id}" }, tache["lien"])
    assert_equal "Tâche", tache["type_label"]
    c = e["items"].find { |i| i["id"] == carte.id }
    assert_equal false, c["completed"]
    assert_equal colonne.title, c["holder"]
    assert_equal({ "app" => "/projects/#{@projet.id}/cards/#{carte.id}" }, c["lien"])
    assert_equal 50, e["limit"]
  end

  test "une tâche dit ses assignés, son échéance, ses commentaires et ses sous-tâches" do
    todoset = outil(@projet, "todoset")
    liste = element(@projet, todoset, Todolist.new, "Liste")
    tache = element(@projet, liste, Todo.new(due_on: Date.new(2026, 12, 24)), "Planter les haies")
    tache.recordable.assignees << @autre
    element(@projet, tache, Todo.new(completed: true, completed_at: 1.hour.ago), "Creuser")
    element(@projet, tache, Todo.new, "Pailler")
    element(@projet, tache, Comment.new(body: "<p>Le 24, c'est bon ?</p>"), nil)

    t = ecran("tasks")["items"].find { |i| i["id"] == tache.id }
    assert_equal [ @autre.full_name ], t["assignees"].map { |a| a["name"] }
    assert_equal "2026-12-24", t["due_on"]
    assert_equal 1, t["comments_count"]
    assert_equal({ "total" => 2, "done" => 1 }, t["subtasks"])
  end

  test "la sous-tâche d'une carte, et le commentaire qui la vise, s'ouvrent dans la v1 : la page React n'en a pas" do
    table = outil(@projet, "card_table")
    colonne = table.children.where(recordable_type: "CardColumn").first
    carte = element(@projet, colonne, Card.new, "Réparer la serre", il_y_a: 3.hours)
    sous_tache = element(@projet, carte, Todo.new, "Changer la vitre", il_y_a: 2.hours)
    commentaire = element(@projet, sous_tache, Comment.new(body: "<p>Vitre commandée.</p>"), nil, il_y_a: 1.hour)

    s = ecran("tasks")["items"].find { |i| i["id"] == sous_tache.id }
    assert_equal({ "v1" => "/ouvrir/recording/#{sous_tache.id}" }, s["lien"])
    c = ecran("comments")["items"].find { |i| i["id"] == commentaire.id }
    assert_equal({ "v1" => "/ouvrir/recording/#{sous_tache.id}" }, c["lien"])
  end

  test "un message dit sa catégorie et ses commentaires" do
    tableau = outil(@projet, "message_board")
    message = element(@projet, tableau, Message.new(body: "<p>Samedi</p>", category: "Annonce"), "Plantation", il_y_a: 2.hours)
    element(@projet, message, Comment.new(body: "<p>J'y serai.</p>"), nil)
    m = ecran("messages")["items"].find { |i| i["id"] == message.id }
    assert_equal "Annonce", m["category"]
    assert_equal 1, m["comments_count"]
  end

  test "les messages avec les emails transférés, l'extrait et la page React du message" do
    tableau = outil(@projet, "message_board")
    message = element(@projet, tableau, Message.new(body: "<p>On plante samedi au verger.</p>"), "Plantation")
    e = ecran("messages")
    m = e["items"].find { |i| i["id"] == message.id }
    assert_equal "On plante samedi au verger.", m["excerpt"]
    assert_equal({ "app" => "/projects/#{@projet.id}/messages/#{message.id}" }, m["lien"])
    assert_nil m["holder"], "un message sous son tableau : la racine ne s'annonce pas"
  end

  test "les fichiers : documents, fichiers envoyés et liens cloud" do
    coffre = outil(@projet, "vault")
    lien = element(@projet, coffre, CloudLink.new(url: "https://drive.exemple.org/x", service: "other"), "Tableur des arrosages")
    e = ecran("files")
    l = e["items"].find { |i| i["id"] == lien.id }
    assert_equal({ "app" => "/projects/#{@projet.id}/documents/link/#{lien.id}" }, l["lien"])
  end

  test "un commentaire mène à ce qu'il commente et en dit le nom" do
    tableau = outil(@projet, "message_board")
    message = element(@projet, tableau, Message.new(body: "<p>Samedi</p>"), "Plantation", il_y_a: 2.hours)
    commentaire = element(@projet, message, Comment.new(body: "<p>J'apporte les bêches.</p>"), nil, il_y_a: 1.hour)
    e = ecran("comments")
    c = e["items"].find { |i| i["id"] == commentaire.id }
    assert_equal "J'apporte les bêches.", c["excerpt"]
    assert_equal "Plantation", c["holder"]
    assert_equal({ "app" => "/projects/#{@projet.id}/messages/#{message.id}" }, c["lien"])
  end

  test "rien d'un autre hub, d'un projet fermé, de la corbeille : la même liste que l'écran v1" do
    todoset = outil(@projet, "todoset")
    liste = element(@projet, todoset, Todolist.new, "Liste")
    element(@projet, liste, Todo.new, "Visible")
    jetee = element(@projet, liste, Todo.new, "À la corbeille")
    jetee.update!(status: "trashed")
    ferme = projet("Cercle fermé", membres: [], access: "invite_only")
    element(ferme, element(ferme, outil(ferme, "todoset"), Todolist.new, "L", par: @autre), Todo.new, "Fermée", par: @autre)
    ailleurs = projet("Ailleurs", hub: hubs(:catalunya))
    element(ailleurs, element(ailleurs, outil(ailleurs, "todoset"), Todolist.new, "L"), Todo.new, "Catalane")

    assert_equal [ "Visible" ], titres(ecran("tasks"))
    get everything_tasks_path(ancienne: 1)
    assert_match "Visible", response.body
    assert_no_match "Fermée", response.body
  end

  test "le filtre par personne : les éléments de cette personne, et seulement une personne du hub" do
    todoset = outil(@projet, "todoset")
    liste = element(@projet, todoset, Todolist.new, "Liste")
    element(@projet, liste, Todo.new, "La mienne")
    element(@projet, liste, Todo.new, "La sienne", par: @autre)

    e = ecran("tasks", person_id: @autre.id)
    assert_equal [ "La sienne" ], titres(e)
    assert_equal @autre.id, e["person_id"]
    assert_includes e["people"].map { |p| p["id"] }, @autre.id

    etranger = User.create!(email_address: "personne@exemple.org", password: "password", first_name: "Personne")
    e = ecran("tasks", person_id: etranger.id)
    assert_nil e["person_id"], "une personne hors du hub n'est jamais retenue"
    assert_equal 2, e["items"].size
    assert_not_includes e["people"].map { |p| p["id"] }, etranger.id
  end

  test "un person_id en tableau ou en hash est ignoré, sans erreur, dans l'API comme dans l'écran v1" do
    todoset = outil(@projet, "todoset")
    liste = element(@projet, todoset, Todolist.new, "Liste")
    element(@projet, liste, Todo.new, "La sienne", par: @autre)
    [ "person_id[]=#{@autre.id}", "person_id[x]=#{@autre.id}" ].each do |requete|
      get "/api/v1/my/everything/tasks?#{requete}"
      assert_response :success, requete
      assert_nil JSON.parse(response.body).dig("everything_screen", "person_id")
      get "/everything/tasks?ancienne=1&#{requete}"
      assert_response :success, requete
      assert_match "La sienne", response.body
    end
  end

  test "50 éléments au plus par écran" do
    tableau = outil(@projet, "message_board")
    51.times { |n| element(@projet, tableau, Message.new(body: "x"), "M#{n}", il_y_a: (n + 1).minutes) }
    e = ecran("messages")
    assert_equal 50, e["items"].size
    assert_equal "M0", e["items"].first["title"]
  end

  test "un écran inconnu : 404 ; un jeton sans projecto : 403 ; sans session : 401" do
    get "/api/v1/my/everything/events"
    assert_response :not_found
    assert_equal "not_found", JSON.parse(response.body).dig("error", "code"), "un 404 JSON, pas la page du routeur"
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "sans-projecto", scopes: %w[academio])
    get "/api/v1/my/everything/tasks", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    delete session_path
    get "/api/v1/my/everything"
    assert_response :unauthorized
  end
end
