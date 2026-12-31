require "test_helper"

# v2 : trois onglets de la lentille Academy, en React :
#   · « Tâches »  : GET/POST /api/v1/my/academy/tasks (`Academio::TasksController`) ;
#   · « Documents » : GET /api/v1/my/academy/documents (`Academio::DocumentsController`) ;
#   · Réglages › « Lieux » : GET /api/v1/my/academy/settings/locations
#     (`Academio::LocationsController#index`).
# La garde est celle de la v1 (le grant `academio` dans le hub courant), et rien
# d'un autre hub ni d'un projet fermé ne passe.
class ApiMyAcademyLensTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @elsewhere = hubs(:catalunya)
    @me = users(:one)
    @other_one = users(:two)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, voit tout
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    @hub.ensure_default_poles!
    @pole = @hub.poles.find_by!(canonical_key: "academy")
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def backstage(&) = Current.set(session: nil, user: @other_one, &)

  def house!(membre: true)
    backstage do
      p = Project.create!(hub: @hub, name: "Équipe Academy", kind: "circle", creator: @other_one, pole: @pole,
                          featured: true, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.project_memberships.create!(user: @me) if membre
      p
    end
  end

  def session!(name, jour:, hub: @hub, membre: true)
    backstage do
      p = Project.create!(hub: hub, name: name, kind: "academy", academy_status: "planned", registration_mode: "closed",
                          creator: @other_one, access: "invite_only", starts_on: jour)
      p.project_memberships.create!(user: @other_one)
      p.project_memberships.create!(user: @me) if membre
      p
    end
  end

  def todoset!(project) = backstage { Academio::SessionTasks.todoset!(project, creator: @other_one) }

  def tache!(project, title, assignee: nil)
    backstage do
      list = todoset!(project).loose_todolist!(creator: @other_one)
      TodoComposer.add!(list, creator: @other_one, attrs: { title: title, assignee_ids: [ assignee&.id ].compact })
    end
  end

  def read(path, params = {})
    get path, params: params
    assert_response :success
    JSON.parse(response.body)
  end

  def without_lens!
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
  end

  # ── Tâches ──────────────────────────────────────────────────────────────

  test "tâches : 403 sans la lentille, comme l'écran v1" do
    without_lens!
    get "/api/v1/my/academy/tasks"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    post "/api/v1/my/academy/tasks", params: { project_id: 1, title: "x" }, headers: ORIGIN
    assert_response :forbidden
  end

  test "tâches : le projet du pôle d'abord, puis les sessions par date ; un projet sans tâche ne prend pas de place" do
    house = house!
    late = session!("Greffe d'avril", jour: Date.current + 60)
    early = session!("Taille d'hiver", jour: Date.current + 10)
    empty = session!("Session vide", jour: Date.current + 20)
    [ house, late, early ].each { |p| tache!(p, "Réserver la salle de #{p.name}") }

    t = read("/api/v1/my/academy/tasks")["academy_tasks"]
    assert_equal [ house.id, early.id, late.id ], t["projets"].map { |p| p["id"] }
    assert_equal [ house.id, late.id, early.id, empty.id ].sort, t["sessions"].map { |s| s["id"] }.sort
    assert_equal house.id, t["sessions"].first["id"]
    assert_equal "a_venir", t["sessions"].first["groupe"]
    winter = t["projets"].second
    assert_equal "Taille d'hiver", winter["nom"]
    assert_equal (Date.current + 10).iso8601, winter["du"]
    assert_equal [ "Réserver la salle de Taille d'hiver" ], winter.dig("todoset", "libres", "taches").map { |x| x["title"] }
    assert_equal @hub.id, winter.dig("projet", "hub_id")
    assert_equal false, winter.dig("projet", "read_only")
    assert_nil t["projets"].first["ouvrir"], "le projet du pôle n'a plus de lien « Ouvrir le projet »"
    assert_nil t["projets"].first["du"], "le projet du pôle n'a pas de dates de session"
    assert_equal({ "miennes" => false, "session_id" => nil }, t["filtre"])
    assert_includes t["personnes"].map { |p| p["id"] }, @other_one.id
    assert_equal "/app/academy/tasks", t["onglets"].find { |o| o["cle"] == "tasks" }["url"]
  end

  test "tâches : le filtre de session met à venir / en cours avant les passées (date décroissante)" do
    house = house!
    upcoming = session!("Taille d'hiver", jour: Date.current + 10)
    more_far = session!("Greffe d'avril", jour: Date.current + 60)
    former = session!("Greffe d'automne", jour: Date.current - 40)
    recent = session!("Taille de septembre", jour: Date.current - 10)
    done = session!("Session clôturée", jour: Date.current + 5)
    done.update!(academy_status: "done")
    backstage { upcoming.install_tool!(kind: "participant_list", name: "Participants", creator: @other_one) }
    tache!(upcoming, "Préparer la salle")

    t = read("/api/v1/my/academy/tasks")["academy_tasks"]
    sessions = t["sessions"]
    assert_equal [ house.id, upcoming.id, more_far.id, done.id, recent.id, former.id ], sessions.map { |s| s["id"] }
    assert_equal %w[a_venir a_venir a_venir passees passees passees], sessions.map { |s| s["groupe"] }
    assert_equal (Date.current - 10).iso8601, sessions.find { |s| s["id"] == recent.id }["du"]
    assert_equal "Ouvrir la session", t["projets"].find { |p| p["id"] == upcoming.id }.dig("ouvrir", "libelle")
    assert_match %r{/app/academy/sessions/\d+/tasks}, t["projets"].find { |p| p["id"] == upcoming.id }.dig("ouvrir", "url")
    assert_nil t["projets"].find { |p| p["id"] == house.id }&.dig("ouvrir")
  end

  # Ce que montrait la page v1 `academio/tasks` pour chaque projet (listes de l'outil Tâches, avatars, accomplies sous le pli) :
  # l'écran React le lit ici.
  test "tâches : les listes de l'outil, les personnes assignées, et les accomplies libres comptées à part" do
    early = session!("Taille d'hiver", jour: Date.current + 10)
    root = todoset!(early)
    list = backstage { Todolist.add_to!(root, creator: @other_one, title: "Logistique") }
    backstage { TodoComposer.add!(list, creator: @other_one, attrs: { title: "Louer les sécateurs", assignee_ids: [ @me.id ] }) }
    done = tache!(early, "Envoyer le programme")
    backstage { done.recordable.complete!(by: @other_one) }

    block = read("/api/v1/my/academy/tasks", session_id: early.id)["academy_tasks"]["projets"].sole
    l = block.dig("todoset", "listes").sole
    assert_equal "Logistique", l["title"].squish
    assert_equal [ "Louer les sécateurs" ], l["taches"].map { |t| t["title"] }
    assert_equal [ @me.id ], l["taches"].first["assignees"].map { |a| a["id"] }, "les avatars des personnes assignées"
    assert_equal [ "Envoyer le programme" ], block.dig("todoset", "libres", "terminees").map { |t| t["title"] }, "les accomplies libres, sous le pli"
    assert_empty block.dig("todoset", "libres", "taches")
  end

  # La lentille n'offre ni abonnement à l'outil ni gestes groupés (la v1 non plus) : le serveur ne les calcule pas.
  test "tâches : sans gestes d'outil, ni abonnement ni personnes ni cibles ne sont calculés (gestes: false)" do
    early = session!("Taille d'hiver", jour: Date.current + 10)
    root = todoset!(early)
    list = backstage { Todolist.add_to!(root, creator: @other_one, title: "Logistique") }
    backstage { TodoComposer.add!(list, creator: @other_one, attrs: { title: "Louer les sécateurs" }) }

    full = ProjectTasks.new(@me, early).as_json[:todoset]
    assert_not_empty full[:personnes], "par défaut (onglet du projet) : les personnes à assigner sont calculées"
    assert_not_empty full[:cibles]

    retained = ProjectTasks.new(@me, early, gestes: false).as_json[:todoset]
    assert_empty retained[:personnes]
    assert_empty retained[:cibles]
    assert_equal false, retained[:abonne]

    block = read("/api/v1/my/academy/tasks", session_id: early.id)["academy_tasks"]["projets"].sole
    assert_empty block.dig("todoset", "personnes")
    assert_empty block.dig("todoset", "cibles")
    assert_equal false, block.dig("todoset", "abonne")
    assert_equal [ "Louer les sécateurs" ], block.dig("todoset", "listes").sole["taches"].map { |t| t["title"] }, "le reste du tableau est intact"
  end

  test "tâches : la session choisie se montre toujours, même sans outil Tâches" do
    empty = session!("Session vide", jour: Date.current + 20)
    t = read("/api/v1/my/academy/tasks", session_id: empty.id)["academy_tasks"]
    assert_equal [ empty.id ], t["projets"].map { |p| p["id"] }
    assert_nil t["projets"].first["todoset"]
    assert_equal empty.id, t.dig("filtre", "session_id")
  end

  test "tâches : rien d'une session fermée ni d'un autre hub, même demandée par son id" do
    closed = session!("Session fermée", jour: Date.current + 5, membre: false)
    elsewhere = session!("Session catalane", jour: Date.current + 5, hub: @elsewhere)
    tache!(closed, "Secret de la session fermée")
    tache!(elsewhere, "Secret catalan")

    [ {}, { session_id: closed.id }, { session_id: elsewhere.id } ].each do |params|
      t = read("/api/v1/my/academy/tasks", params)["academy_tasks"]
      ids = t["projets"].map { |p| p["id"] } + t["sessions"].map { |s| s["id"] }
      assert_not_includes ids, closed.id
      assert_not_includes ids, elsewhere.id
      assert_no_match(/Secret/, response.body)
      assert_nil t.dig("filtre", "session_id"), "un id étranger est ignoré"
    end
  end

  test "tâches : une session datée seulement par ses séances porte leurs dates, et le filtre de session la retrouve" do
    du = Date.current + 90
    class_sessions = backstage do
      p = Project.create!(hub: @hub, name: "Focus par séances", kind: "academy", academy_status: "planned", registration_mode: "closed",
                          creator: @other_one, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.project_memberships.create!(user: @me)
      calendar = p.install_tool!(kind: "schedule", name: "Calendrier", creator: @other_one).root_recording
      Recording.compose!(bucket: p, creator: @other_one, parent: calendar,
                         recordable: ScheduleEntry.new(starts_at: du.in_time_zone.change(hour: 9), ends_at: (du + 4).in_time_zone.change(hour: 17)),
                         title: "Séance")
      p
    end
    tache!(class_sessions, "Réserver la salle")

    t = read("/api/v1/my/academy/tasks", session_id: class_sessions.id)["academy_tasks"]
    block = t["projets"].sole
    assert_equal [ du.iso8601, (du + 4).iso8601 ], block.values_at("du", "au")
    assert_equal class_sessions.id, t.dig("filtre", "session_id")
  end

  test "tâches : « Les miennes » ne garde que les tâches assignées, et retire un projet sans tâche à soi" do
    early = session!("Taille d'hiver", jour: Date.current + 10)
    late = session!("Greffe d'avril", jour: Date.current + 60)
    tache!(early, "Pour moi", assignee: @me)
    tache!(early, "Pour l'autre", assignee: @other_one)
    tache!(late, "Seulement pour l'autre", assignee: @other_one)

    t = read("/api/v1/my/academy/tasks", filtre: "miennes")["academy_tasks"]
    assert_equal [ early.id ], t["projets"].map { |p| p["id"] }
    assert_equal [ "Pour moi" ], t["projets"].first.dig("todoset", "libres", "taches").map { |x| x["title"] }
    assert t.dig("filtre", "miennes")
  end

  test "tâches : ajouter pose une tâche libre dans le projet choisi, outil installé au besoin" do
    empty = session!("Session vide", jour: Date.current + 20)
    foreign = users(:two) # du hub, donc assignable
    assert_difference -> { Recording.where(recordable_type: "Todo", bucket_id: empty.id).count }, 1 do
      post "/api/v1/my/academy/tasks", params: { project_id: empty.id, title: "  Imprimer   les feuilles ", due_on: (Date.current + 3).iso8601,
                                                 assignee_ids: [ foreign.id ] }, headers: ORIGIN
    end
    assert_response :created
    body = JSON.parse(response.body)["tache"]
    assert_equal "Imprimer les feuilles", body["title"]
    todo = Recording.find(body["id"]).recordable
    assert_equal Date.current + 3, todo.due_on
    assert_equal [ foreign.id ], todo.assignee_ids
  end

  test "tâches : ajouter refuse un projet hors de l'onglet, une écriture d'une autre origine, et n'assigne personne d'ailleurs" do
    closed = session!("Session fermée", jour: Date.current + 5, membre: false)
    elsewhere = session!("Session catalane", jour: Date.current + 5, hub: @elsewhere)
    [ closed, elsewhere ].each do |p|
      post "/api/v1/my/academy/tasks", params: { project_id: p.id, title: "Intrusion" }, headers: ORIGIN
      assert_response :not_found
    end

    early = session!("Taille d'hiver", jour: Date.current + 10)
    post "/api/v1/my/academy/tasks", params: { project_id: early.id, title: "Sans origine" }, headers: { "Origin" => "https://ailleurs.example" }
    assert_response :forbidden

    unknown = User.create!(email_address: "personne@exemple.org", password: "motdepasse-long-123", first_name: "Personne")
    post "/api/v1/my/academy/tasks", params: { project_id: early.id, title: "Avec un inconnu", assignee_ids: [ unknown.id ] }, headers: ORIGIN
    assert_response :created
    assert_empty Recording.find(JSON.parse(response.body).dig("tache", "id")).recordable.assignee_ids
  end

  test "nouvelle liste : une session sans outil Tâches le reçoit avec sa liste, en un geste (v1 create_list)" do
    empty = session!("Session vide", jour: Date.current + 20)
    assert_nil backstage { Academio::SessionTasks.todoset(empty) }

    assert_difference -> { Recording.where(recordable_type: "Todolist", bucket_id: empty.id).count }, 1 do
      post "/api/v1/my/academy/tasks/lists", params: { project_id: empty.id, title: "  Avant   la session ", description: "<p>Le matériel</p>", track_on_hill: true },
                                              headers: ORIGIN
    end
    assert_response :created
    body = JSON.parse(response.body)["liste"]
    todoset = Academio::SessionTasks.todoset(empty)
    assert_equal todoset.id, body["todoset_id"]
    list = Recording.find(body["id"])
    assert_equal todoset.id, list.parent_id
    assert_equal "Avant la session", list.title.squish
    assert_includes list.recordable.description.to_plain_text, "Le matériel"
    assert list.recordable.tracked_on_hill

    t = read("/api/v1/my/academy/tasks", session_id: empty.id)["academy_tasks"]
    assert_equal [ "Avant la session" ], t["projets"].first.dig("todoset", "listes").map { |l| l["title"].squish }
  end

  test "nouvelle liste : un outil Tâches déjà installé n'est pas dupliqué" do
    project = session!("Taille d'hiver", jour: Date.current + 10)
    root = todoset!(project)
    post "/api/v1/my/academy/tasks/lists", params: { project_id: project.id, title: "Après" }, headers: ORIGIN
    assert_response :created
    assert_equal 1, project.tools.where(kind: "todoset").count
    assert_equal root.id, JSON.parse(response.body).dig("liste", "todoset_id")
  end

  test "nouvelle liste : sans titre, 422 et rien n'est créé, pas même l'outil" do
    empty = session!("Session vide", jour: Date.current + 20)
    post "/api/v1/my/academy/tasks/lists", params: { project_id: empty.id, title: "   " }, headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal "title_required", JSON.parse(response.body).dig("error", "code")
    assert_nil Academio::SessionTasks.todoset(empty)
  end

  test "nouvelle liste : 404 hors de l'onglet (session fermée, autre hub), refus d'une autre origine, 403 sans la lentille" do
    empty = session!("Session vide", jour: Date.current + 20)
    closed = session!("Session fermée", jour: Date.current + 5, membre: false)
    elsewhere = session!("Session catalane", jour: Date.current + 5, hub: @elsewhere)

    [ closed, elsewhere ].each do |p|
      post "/api/v1/my/academy/tasks/lists", params: { project_id: p.id, title: "Intrusion" }, headers: ORIGIN
      assert_response :not_found
      assert_nil backstage { Academio::SessionTasks.todoset(p) }
    end

    post "/api/v1/my/academy/tasks/lists", params: { project_id: empty.id, title: "Sans origine" }, headers: { "Origin" => "https://ailleurs.example" }
    assert_response :forbidden
    assert_nil Academio::SessionTasks.todoset(empty)

    without_lens!
    post "/api/v1/my/academy/tasks/lists", params: { project_id: empty.id, title: "x" }, headers: ORIGIN
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    assert_nil Academio::SessionTasks.todoset(empty)
  end

  # ── Documents ───────────────────────────────────────────────────────────

  test "documents : le coffre du projet du pôle Academy, et le dossier des formateur·rices" do
    house = house!
    vault = backstage { house.install_tool!(kind: "vault", name: "Docs", creator: @other_one).root_recording }
    d = read("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal({ "id" => house.id, "nom" => "Équipe Academy" }, d["projet"])
    assert_equal vault.id, d["racine_id"]
    assert_nil d["absence"]
    assert_nil d["dossier_formateurs_id"], "une lecture ne crée pas le dossier"
    assert_equal "/app/academy/documents", d["onglets"].find { |o| o["cle"] == "documents" }["url"]

    folder = Current.set(session: nil, user: @other_one) { MySemisto::TrainerResources.new(@hub).ensure!(creator: @other_one) }
    d = read("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal folder.id, d["dossier_formateurs_id"]
    assert_match(/formateur/, d["avis_formateurs"])
  end

  test "documents : l'absence dit laquelle (pas de projet, pas de coffre)" do
    d = read("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal "no_project", d.dig("absence", "cle")
    assert_equal "Aucun projet du pôle Academy", d.dig("absence", "titre")
    assert_nil d["racine_id"]

    house = house!(membre: false)
    d = read("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal "no_vault", d.dig("absence", "cle")
    assert_equal "Le projet Équipe Academy n'a pas d'outil Docs et fichiers", d.dig("absence", "titre")

    # Comme la v1 (`visible_recording!` sur `openable_recordings`) : un projet
    # du hub qui n'est pas une session s'ouvre en lecture à ses membres.
    vault = backstage { house.install_tool!(kind: "vault", name: "Docs", creator: @other_one).root_recording }
    d = read("/api/v1/my/academy/documents")["academy_documents"]
    assert_nil d["absence"]
    assert_equal vault.id, d["racine_id"]
  end

  test "documents : 403 sans la lentille" do
    without_lens!
    get "/api/v1/my/academy/documents"
    assert_response :forbidden
    post "/api/v1/my/academy/documents/trainers_folder", headers: ORIGIN
    assert_response :forbidden
  end

  # La v1 faisait naître le dossier « Espace formateur » en rendant la page (`Academio::DocumentsController#show`) pour quelqu'un
  # qui écrit dans le projet ; la page redirige maintenant vers l'écran React, qui fait ce geste par cette porte.
  test "documents : peut_ecrire dit si la personne écrit dans le projet du coffre" do
    house = house!
    backstage { house.install_tool!(kind: "vault", name: "Docs", creator: @other_one) }
    assert_equal true, read("/api/v1/my/academy/documents").dig("academy_documents", "peut_ecrire")

    elsewhere = backstage do
      p = Project.create!(hub: @hub, name: "Autre équipe", kind: "circle", creator: @other_one, pole: @pole, featured: true, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.install_tool!(kind: "vault", name: "Docs", creator: @other_one)
      p
    end
    backstage { house.update!(featured: false) }
    d = read("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal elsewhere.id, d.dig("projet", "id")
    assert_equal false, d["peut_ecrire"], "tout projet se lit, seul·e un·e membre y écrit"
  end

  test "dossier des formateur·rices : une personne qui écrit le fait naître, une seule fois, dans le coffre du projet" do
    house = house!
    vault = backstage { house.install_tool!(kind: "vault", name: "Docs", creator: @other_one).root_recording }
    assert_nil MySemisto::TrainerResources.folder_for(@hub)

    assert_difference -> { vault.children.where(recordable_type: "Vault").count }, 1 do
      post "/api/v1/my/academy/documents/trainers_folder", headers: ORIGIN
    end
    assert_response :created
    folder = MySemisto::TrainerResources.folder_for(@hub)
    assert_equal folder.id, JSON.parse(response.body)["dossier_formateurs_id"]
    assert_equal vault.id, folder.parent_id
    assert folder.recordable.shared_with_trainers
    assert_equal @me.id, folder.creator_id

    assert_no_difference -> { Recording.count } do
      post "/api/v1/my/academy/documents/trainers_folder", headers: ORIGIN
    end
    assert_response :ok
    assert_equal folder.id, JSON.parse(response.body)["dossier_formateurs_id"]
    assert_equal folder.id, read("/api/v1/my/academy/documents").dig("academy_documents", "dossier_formateurs_id")
  end

  test "dossier des formateur·rices : en lecture seule 403, sans coffre 404, en prise d'identité 403, et rien n'est créé" do
    house = house!(membre: false)
    post "/api/v1/my/academy/documents/trainers_folder", headers: ORIGIN
    assert_response :not_found, "sans outil Docs et fichiers"

    vault = backstage { house.install_tool!(kind: "vault", name: "Docs", creator: @other_one).root_recording }
    assert_no_difference -> { Recording.count } do
      post "/api/v1/my/academy/documents/trainers_folder", headers: ORIGIN
    end
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    assert_empty vault.children.where(recordable_type: "Vault")

    house.project_memberships.create!(user: @me)
    @me.update!(superadmin: true)
    InterfaceGrant.find_or_create_by!(user: @other_one, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    @hub.memberships.find_or_create_by!(user: @other_one) { |m| m.role = "member" }
    post "/api/v1/network/impersonations", params: { user_id: @other_one.id, hub_id: @hub.id }, as: :json, headers: ORIGIN
    assert_response :created
    assert_no_difference -> { Recording.count } do
      post "/api/v1/my/academy/documents/trainers_folder", headers: ORIGIN
    end
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
  end

  test "dossier des formateur·rices : un coffre d'un autre hub n'est jamais touché" do
    elsewhere_hub = @elsewhere
    pole = elsewhere_hub.tap(&:ensure_default_poles!).poles.find_by!(canonical_key: "academy")
    vault = backstage do
      project = Project.create!(hub: elsewhere_hub, name: "Académie ailleurs", kind: "circle", creator: @other_one, pole: pole, featured: true)
      project.project_memberships.create!(user: @other_one)
      project.project_memberships.create!(user: @me)
      project.install_tool!(kind: "vault", name: "Docs", creator: @other_one).root_recording
    end

    post "/api/v1/my/academy/documents/trainers_folder", headers: ORIGIN
    assert_response :not_found
    assert_empty vault.children.where(recordable_type: "Vault")
  end

  # ── Réglages › Lieux ───────────────────────────────────────────────────

  test "lieux : les lieux du hub par nom, jamais ceux d'un autre hub" do
    @hub.training_locations.create!(name: "Verger du Nord", address: "Rue des Pommiers 1, 5000 Namur",
                                    description: "<p>Accès <b>PMR</b></p>", capacity: 24, has_accommodation: true, location_type: "Ferme")
    @hub.training_locations.create!(name: "Atelier", address: "")
    @elsewhere.training_locations.create!(name: "Masia catalane")

    l = read("/api/v1/my/academy/settings/locations")["academy_locations"]
    assert_equal [ "Atelier", "Verger du Nord" ], l["lieux"].map { |x| x["nom"] }
    orchard = l["lieux"].last
    assert_equal "Accès PMR", orchard["description"]
    assert_equal 24, orchard["capacite"]
    assert orchard["hebergement"]
    assert_equal "Ferme", orchard["type"]
    assert_equal "/app/academy/directory/venues/#{orchard["id"]}", orchard["url"]
    assert_nil l["lieux"].first["adresse"]
    assert_no_match(/Masia/, response.body)
    assert_equal [ [ "promo_codes", "Codes promo", "/app/academy/settings/promo-codes" ], [ "gift_vouchers", "Bons-cadeaux", "/app/academy/gift-vouchers" ] ],
                 l["sous_onglets"].map { |o| o.values_at("cle", "libelle", "url") }
  end

  test "lieux : 403 sans la lentille" do
    without_lens!
    get "/api/v1/my/academy/settings/locations"
    assert_response :forbidden
  end

  # ── La fiche d'un lieu (écran v1 /academio/locations/:id/edit) ─────────────

  def academy_project!(venue)
    Project.create!(hub: @hub, name: "Session au verger", kind: "academy", creator: @me, access: "invite_only", training_location: venue)
  end

  test "fiche d'un lieu : les champs de la v1, les types du hub, le prix de la suppression" do
    size = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    registry = @hub.training_types.create!(name: "Greffe", color: "#22C55E")
    poda = @elsewhere.training_types.create!(name: "Poda", color: "#3B82F6")
    venue = @hub.training_locations.create!(name: "Verger du Nord", address: "Rue des Pommiers 1", capacity: 24, has_accommodation: true,
                                           location_type: "Ferme", country: "Belgique", latitude: 50.4669, website_url: "https://exemple.org",
                                           description: "Accès PMR", photo_gallery: "https://exemple.org/a.jpg\nhttps://exemple.org/b.jpg",
                                           compatible_training_type_ids: [ size.id ])
    # Une donnée ancienne qui pointe vers un type d'un autre hub (la validation
    # l'interdit désormais) : la fiche ne la rend pas.
    venue.update_column(:compatible_training_type_ids, [ size.id, poda.id ])
    academy_project!(venue)

    f = read("/api/v1/my/academy/settings/locations/#{venue.id}")["academy_location"]
    l = f["lieu"]
    assert_equal [ "Verger du Nord", "Ferme", "Rue des Pommiers 1", 24, "Belgique", true, "https://exemple.org", "Accès PMR" ],
                 l.values_at("nom", "type", "adresse", "capacite", "pays", "hebergement", "site_web", "description")
    assert_equal "50.4669", l["latitude"].to_f.round(4).to_s
    assert_nil l["longitude"]
    assert_equal [ "https://exemple.org/a.jpg", "https://exemple.org/b.jpg" ], l["galerie"]
    assert_equal [ size.id ], l["types_compatibles"], "un type d'un autre hub ne revient pas"
    assert_equal [ "Greffe", "Taille" ], f["types"].map { |t| t["nom"] }
    assert_equal({ "id" => registry.id, "nom" => "Greffe", "couleur" => "#22C55E" }, f["types"].first)
    assert_equal 1, f["sessions_rattachees"]
    assert_equal [ "promo_codes", "gift_vouchers" ], f["sous_onglets"].map { |o| o["cle"] }
    assert_no_match(/Poda/, response.body)
  end

  test "fiche d'un lieu : l'écran écrit et supprime par les portes existantes" do
    size = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    venue = @hub.training_locations.create!(name: "Verger du Nord", capacity: 24)
    origin = { "Origin" => "http://www.example.com" }
    patch "/api/v1/academio/locations/#{venue.id}", headers: origin, as: :json, params: {
      name: "Verger du Sud", location_type: "Ferme", address: "", capacity: nil, country: "", has_accommodation: true,
      latitude: "50.1", longitude: "", website_url: "", description: "", photo_gallery: "https://exemple.org/c.jpg\n\n",
      compatible_training_type_ids: [ size.id ]
    }
    assert_response :success
    venue.reload
    assert_equal "Verger du Sud", venue.name
    assert_nil venue.capacity
    assert_equal [ "https://exemple.org/c.jpg" ], venue.photo_gallery
    assert_equal [ size.id ], venue.compatible_training_type_ids

    project = academy_project!(venue)
    delete "/api/v1/academio/locations/#{venue.id}", headers: origin
    assert_response :no_content
    assert_nil project.reload.training_location_id, "comme en v1, les sessions perdent leur lieu"
  end

  test "fiche d'un lieu : l'API refuse une coordonnée qui n'est pas un décimal ou sort de ses bornes, et un type d'un autre hub" do
    venue = @hub.training_locations.create!(name: "Verger du Nord", latitude: 50.4669, longitude: 4.8675)
    poda = @elsewhere.training_types.create!(name: "Poda", color: "#3B82F6")
    origin = { "Origin" => "http://www.example.com" }
    [ { latitude: "abc" }, { latitude: "50,4" }, { latitude: "90.5" }, { longitude: "-180.1" }, { compatible_training_type_ids: [ poda.id ] } ].each do |fields|
      patch "/api/v1/academio/locations/#{venue.id}", headers: origin, as: :json, params: fields
      assert_response :unprocessable_content, fields.inspect
      venue.reload
      assert_equal [ 50.4669, 4.8675 ], [ venue.latitude.to_f, venue.longitude.to_f ], fields.inspect
      assert_empty venue.compatible_training_type_ids, fields.inspect
    end
    patch "/api/v1/academio/locations/#{venue.id}", headers: origin, as: :json, params: { compatible_training_type_ids: [ poda.id ] }
    assert_match(/Types d'activité adaptés doivent être des types d'activité de ce hub/, response.body)

    patch "/api/v1/academio/locations/#{venue.id}", headers: origin, as: :json, params: { latitude: "-12.5", longitude: "" }
    assert_response :success
    assert_equal [ -12.5, nil ], [ venue.reload.latitude.to_f, venue.longitude ]

    # Un id resté d'un type supprimé depuis ne bloque pas l'enregistrement.
    size = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    venue.update!(compatible_training_type_ids: [ size.id ])
    size.destroy!
    patch "/api/v1/academio/locations/#{venue.id}", headers: origin, as: :json, params: { name: "Verger" }
    assert_response :success

    # Une coordonnée hors bornes déjà en base (la v1 ne bornait pas) ne bloque
    # pas un enregistrement qui ne la change pas, ni en v2 ni depuis l'écran v1.
    venue.update_columns(latitude: 450.5)
    patch "/api/v1/academio/locations/#{venue.id}", headers: origin, as: :json, params: { name: "Verger Q", latitude: "450.5" }
    assert_response :success
    assert_equal "Verger Q", venue.reload.name
    patch "/api/v1/academio/locations/#{venue.id}", headers: origin, as: :json, params: { latitude: "451" }
    assert_response :unprocessable_content
  end

  test "fiche d'un lieu : un lieu d'un autre hub n'existe pas (404), ni à lire ni à écrire ; 403 sans la lentille" do
    elsewhere = @elsewhere.training_locations.create!(name: "Masia catalane")
    get "/api/v1/my/academy/settings/locations/#{elsewhere.id}"
    assert_response :not_found
    assert_no_match(/Masia/, response.body)
    patch "/api/v1/academio/locations/#{elsewhere.id}", headers: { "Origin" => "http://www.example.com" }, as: :json, params: { name: "Pris" }
    assert_response :not_found
    assert_equal "Masia catalane", elsewhere.reload.name

    venue = @hub.training_locations.create!(name: "Verger du Nord")
    without_lens!
    get "/api/v1/my/academy/settings/locations/#{venue.id}"
    assert_response :forbidden
    assert_no_match(/Verger/, response.body)
  end
end
