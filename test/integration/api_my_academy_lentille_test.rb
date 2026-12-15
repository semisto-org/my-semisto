require "test_helper"

# v2 : trois onglets de la lentille Academy, en React :
#   · « Tâches »  : GET/POST /api/v1/my/academy/tasks (`Academio::TasksController`) ;
#   · « Documents » : GET /api/v1/my/academy/documents (`Academio::DocumentsController`) ;
#   · Réglages › « Lieux » : GET /api/v1/my/academy/settings/locations
#     (`Academio::LocationsController#index`).
# La garde est celle de la v1 (le grant `academio` dans le hub courant), et rien
# d'un autre hub ni d'un projet fermé ne passe.
class ApiMyAcademyLentilleTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    @moi = users(:one)
    @autre = users(:two)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, voit tout
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @hub.ensure_default_poles!
    @pole = @hub.poles.find_by!(canonical_key: "academy")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def en_coulisse(&) = Current.set(session: nil, user: @autre, &)

  def maison!(membre: true)
    en_coulisse do
      p = Project.create!(hub: @hub, name: "Équipe Academy", kind: "circle", creator: @autre, pole: @pole,
                          featured: true, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi) if membre
      p
    end
  end

  def session!(nom, jour:, hub: @hub, membre: true)
    en_coulisse do
      p = Project.create!(hub: hub, name: nom, kind: "academy", academy_status: "planned", registration_mode: "closed",
                          creator: @autre, access: "invite_only", starts_on: jour)
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi) if membre
      p
    end
  end

  def todoset!(projet) = en_coulisse { Academio::SessionTasks.todoset!(projet, creator: @autre) }

  def tache!(projet, titre, assignee: nil)
    en_coulisse do
      liste = todoset!(projet).loose_todolist!(creator: @autre)
      TodoComposer.add!(liste, creator: @autre, attrs: { title: titre, assignee_ids: [ assignee&.id ].compact })
    end
  end

  def lire(chemin, params = {})
    get chemin, params: params
    assert_response :success
    JSON.parse(response.body)
  end

  def sans_lentille!
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
  end

  # ── Tâches ──────────────────────────────────────────────────────────────

  test "tâches : 403 sans la lentille, comme l'écran v1" do
    sans_lentille!
    get "/api/v1/my/academy/tasks"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    post "/api/v1/my/academy/tasks", params: { project_id: 1, title: "x" }, headers: ORIGINE
    assert_response :forbidden
  end

  test "tâches : le projet du pôle d'abord, puis les sessions par date ; un projet sans tâche ne prend pas de place" do
    maison = maison!
    tard = session!("Greffe d'avril", jour: Date.current + 60)
    tot = session!("Taille d'hiver", jour: Date.current + 10)
    vide = session!("Session vide", jour: Date.current + 20)
    [ maison, tard, tot ].each { |p| tache!(p, "Réserver la salle de #{p.name}") }

    t = lire("/api/v1/my/academy/tasks")["academy_tasks"]
    assert_equal [ maison.id, tot.id, tard.id ], t["projets"].map { |p| p["id"] }
    assert_equal [ maison.id, tard.id, tot.id, vide.id ].sort, t["sessions"].map { |s| s["id"] }.sort
    assert_equal maison.id, t["sessions"].first["id"]
    assert_equal "a_venir", t["sessions"].first["groupe"]
    hiver = t["projets"].second
    assert_equal "Taille d'hiver", hiver["nom"]
    assert_equal (Date.current + 10).iso8601, hiver["du"]
    assert_equal [ "Réserver la salle de Taille d'hiver" ], hiver.dig("todoset", "libres", "taches").map { |x| x["title"] }
    assert_equal @hub.id, hiver.dig("projet", "hub_id")
    assert_equal false, hiver.dig("projet", "read_only")
    assert_nil t["projets"].first["ouvrir"], "le projet du pôle n'a plus de lien « Ouvrir le projet »"
    assert_nil t["projets"].first["du"], "le projet du pôle n'a pas de dates de session"
    assert_equal({ "miennes" => false, "session_id" => nil }, t["filtre"])
    assert_includes t["personnes"].map { |p| p["id"] }, @autre.id
    assert_equal "/app/academy/taches", t["onglets"].find { |o| o["cle"] == "tasks" }["url"]
  end

  test "tâches : le filtre de session met à venir / en cours avant les passées (date décroissante)" do
    maison = maison!
    avenir = session!("Taille d'hiver", jour: Date.current + 10)
    plus_loin = session!("Greffe d'avril", jour: Date.current + 60)
    ancienne = session!("Greffe d'automne", jour: Date.current - 40)
    recente = session!("Taille de septembre", jour: Date.current - 10)
    faite = session!("Session clôturée", jour: Date.current + 5)
    faite.update!(academy_status: "done")
    en_coulisse { avenir.install_tool!(kind: "participant_list", name: "Participants", creator: @autre) }
    tache!(avenir, "Préparer la salle")

    t = lire("/api/v1/my/academy/tasks")["academy_tasks"]
    sessions = t["sessions"]
    assert_equal [ maison.id, avenir.id, plus_loin.id, faite.id, recente.id, ancienne.id ], sessions.map { |s| s["id"] }
    assert_equal %w[a_venir a_venir a_venir passees passees passees], sessions.map { |s| s["groupe"] }
    assert_equal (Date.current - 10).iso8601, sessions.find { |s| s["id"] == recente.id }["du"]
    assert_equal "Ouvrir la session", t["projets"].find { |p| p["id"] == avenir.id }.dig("ouvrir", "libelle")
    assert_match %r{/app/academy/sessions/\d+/taches}, t["projets"].find { |p| p["id"] == avenir.id }.dig("ouvrir", "url")
    assert_nil t["projets"].find { |p| p["id"] == maison.id }&.dig("ouvrir")
  end

  # Ce que montrait la page v1 `academio/tasks` pour chaque projet (listes de l'outil Tâches, avatars, accomplies sous le pli) :
  # l'écran React le lit ici.
  test "tâches : les listes de l'outil, les personnes assignées, et les accomplies libres comptées à part" do
    tot = session!("Taille d'hiver", jour: Date.current + 10)
    racine = todoset!(tot)
    liste = en_coulisse { Todolist.add_to!(racine, creator: @autre, title: "Logistique") }
    en_coulisse { TodoComposer.add!(liste, creator: @autre, attrs: { title: "Louer les sécateurs", assignee_ids: [ @moi.id ] }) }
    faite = tache!(tot, "Envoyer le programme")
    en_coulisse { faite.recordable.complete!(by: @autre) }

    bloc = lire("/api/v1/my/academy/tasks", session_id: tot.id)["academy_tasks"]["projets"].sole
    l = bloc.dig("todoset", "listes").sole
    assert_equal "Logistique", l["title"].squish
    assert_equal [ "Louer les sécateurs" ], l["taches"].map { |t| t["title"] }
    assert_equal [ @moi.id ], l["taches"].first["assignees"].map { |a| a["id"] }, "les avatars des personnes assignées"
    assert_equal [ "Envoyer le programme" ], bloc.dig("todoset", "libres", "terminees").map { |t| t["title"] }, "les accomplies libres, sous le pli"
    assert_empty bloc.dig("todoset", "libres", "taches")
  end

  # La lentille n'offre ni abonnement à l'outil ni gestes groupés (la v1 non plus) : le serveur ne les calcule pas.
  test "tâches : sans gestes d'outil, ni abonnement ni personnes ni cibles ne sont calculés (gestes: false)" do
    tot = session!("Taille d'hiver", jour: Date.current + 10)
    racine = todoset!(tot)
    liste = en_coulisse { Todolist.add_to!(racine, creator: @autre, title: "Logistique") }
    en_coulisse { TodoComposer.add!(liste, creator: @autre, attrs: { title: "Louer les sécateurs" }) }

    complet = TachesDuProjet.new(@moi, tot).as_json[:todoset]
    assert_not_empty complet[:personnes], "par défaut (onglet du projet) : les personnes à assigner sont calculées"
    assert_not_empty complet[:cibles]

    retenu = TachesDuProjet.new(@moi, tot, gestes: false).as_json[:todoset]
    assert_empty retenu[:personnes]
    assert_empty retenu[:cibles]
    assert_equal false, retenu[:abonne]

    bloc = lire("/api/v1/my/academy/tasks", session_id: tot.id)["academy_tasks"]["projets"].sole
    assert_empty bloc.dig("todoset", "personnes")
    assert_empty bloc.dig("todoset", "cibles")
    assert_equal false, bloc.dig("todoset", "abonne")
    assert_equal [ "Louer les sécateurs" ], bloc.dig("todoset", "listes").sole["taches"].map { |t| t["title"] }, "le reste du tableau est intact"
  end

  test "tâches : la session choisie se montre toujours, même sans outil Tâches" do
    vide = session!("Session vide", jour: Date.current + 20)
    t = lire("/api/v1/my/academy/tasks", session_id: vide.id)["academy_tasks"]
    assert_equal [ vide.id ], t["projets"].map { |p| p["id"] }
    assert_nil t["projets"].first["todoset"]
    assert_equal vide.id, t.dig("filtre", "session_id")
  end

  test "tâches : rien d'une session fermée ni d'un autre hub, même demandée par son id" do
    fermee = session!("Session fermée", jour: Date.current + 5, membre: false)
    ailleurs = session!("Session catalane", jour: Date.current + 5, hub: @ailleurs)
    tache!(fermee, "Secret de la session fermée")
    tache!(ailleurs, "Secret catalan")

    [ {}, { session_id: fermee.id }, { session_id: ailleurs.id } ].each do |params|
      t = lire("/api/v1/my/academy/tasks", params)["academy_tasks"]
      ids = t["projets"].map { |p| p["id"] } + t["sessions"].map { |s| s["id"] }
      assert_not_includes ids, fermee.id
      assert_not_includes ids, ailleurs.id
      assert_no_match(/Secret/, response.body)
      assert_nil t.dig("filtre", "session_id"), "un id étranger est ignoré"
    end
  end

  test "tâches : une session datée seulement par ses séances porte leurs dates, et le filtre de session la retrouve" do
    du = Date.current + 90
    seances = en_coulisse do
      p = Project.create!(hub: @hub, name: "Focus par séances", kind: "academy", academy_status: "planned", registration_mode: "closed",
                          creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi)
      calendrier = p.install_tool!(kind: "schedule", name: "Calendrier", creator: @autre).root_recording
      Recording.compose!(bucket: p, creator: @autre, parent: calendrier,
                         recordable: ScheduleEntry.new(starts_at: du.in_time_zone.change(hour: 9), ends_at: (du + 4).in_time_zone.change(hour: 17)),
                         title: "Séance")
      p
    end
    tache!(seances, "Réserver la salle")

    t = lire("/api/v1/my/academy/tasks", session_id: seances.id)["academy_tasks"]
    bloc = t["projets"].sole
    assert_equal [ du.iso8601, (du + 4).iso8601 ], bloc.values_at("du", "au")
    assert_equal seances.id, t.dig("filtre", "session_id")
  end

  test "tâches : « Les miennes » ne garde que les tâches assignées, et retire un projet sans tâche à soi" do
    tot = session!("Taille d'hiver", jour: Date.current + 10)
    tard = session!("Greffe d'avril", jour: Date.current + 60)
    tache!(tot, "Pour moi", assignee: @moi)
    tache!(tot, "Pour l'autre", assignee: @autre)
    tache!(tard, "Seulement pour l'autre", assignee: @autre)

    t = lire("/api/v1/my/academy/tasks", filtre: "miennes")["academy_tasks"]
    assert_equal [ tot.id ], t["projets"].map { |p| p["id"] }
    assert_equal [ "Pour moi" ], t["projets"].first.dig("todoset", "libres", "taches").map { |x| x["title"] }
    assert t.dig("filtre", "miennes")
  end

  test "tâches : ajouter pose une tâche libre dans le projet choisi, outil installé au besoin" do
    vide = session!("Session vide", jour: Date.current + 20)
    etrangere = users(:two) # du hub, donc assignable
    assert_difference -> { Recording.where(recordable_type: "Todo", bucket_id: vide.id).count }, 1 do
      post "/api/v1/my/academy/tasks", params: { project_id: vide.id, title: "  Imprimer   les feuilles ", due_on: (Date.current + 3).iso8601,
                                                 assignee_ids: [ etrangere.id ] }, headers: ORIGINE
    end
    assert_response :created
    corps = JSON.parse(response.body)["tache"]
    assert_equal "Imprimer les feuilles", corps["title"]
    todo = Recording.find(corps["id"]).recordable
    assert_equal Date.current + 3, todo.due_on
    assert_equal [ etrangere.id ], todo.assignee_ids
  end

  test "tâches : ajouter refuse un projet hors de l'onglet, une écriture d'une autre origine, et n'assigne personne d'ailleurs" do
    fermee = session!("Session fermée", jour: Date.current + 5, membre: false)
    ailleurs = session!("Session catalane", jour: Date.current + 5, hub: @ailleurs)
    [ fermee, ailleurs ].each do |p|
      post "/api/v1/my/academy/tasks", params: { project_id: p.id, title: "Intrusion" }, headers: ORIGINE
      assert_response :not_found
    end

    tot = session!("Taille d'hiver", jour: Date.current + 10)
    post "/api/v1/my/academy/tasks", params: { project_id: tot.id, title: "Sans origine" }, headers: { "Origin" => "https://ailleurs.example" }
    assert_response :forbidden

    inconnu = User.create!(email_address: "personne@exemple.org", password: "motdepasse-long-123", first_name: "Personne")
    post "/api/v1/my/academy/tasks", params: { project_id: tot.id, title: "Avec un inconnu", assignee_ids: [ inconnu.id ] }, headers: ORIGINE
    assert_response :created
    assert_empty Recording.find(JSON.parse(response.body).dig("tache", "id")).recordable.assignee_ids
  end

  test "nouvelle liste : une session sans outil Tâches le reçoit avec sa liste, en un geste (v1 create_list)" do
    vide = session!("Session vide", jour: Date.current + 20)
    assert_nil en_coulisse { Academio::SessionTasks.todoset(vide) }

    assert_difference -> { Recording.where(recordable_type: "Todolist", bucket_id: vide.id).count }, 1 do
      post "/api/v1/my/academy/tasks/lists", params: { project_id: vide.id, title: "  Avant   la session ", description: "<p>Le matériel</p>", track_on_hill: true },
                                              headers: ORIGINE
    end
    assert_response :created
    corps = JSON.parse(response.body)["liste"]
    todoset = Academio::SessionTasks.todoset(vide)
    assert_equal todoset.id, corps["todoset_id"]
    liste = Recording.find(corps["id"])
    assert_equal todoset.id, liste.parent_id
    assert_equal "Avant la session", liste.title.squish
    assert_includes liste.recordable.description.to_plain_text, "Le matériel"
    assert liste.recordable.tracked_on_hill

    t = lire("/api/v1/my/academy/tasks", session_id: vide.id)["academy_tasks"]
    assert_equal [ "Avant la session" ], t["projets"].first.dig("todoset", "listes").map { |l| l["title"].squish }
  end

  test "nouvelle liste : un outil Tâches déjà installé n'est pas dupliqué" do
    projet = session!("Taille d'hiver", jour: Date.current + 10)
    racine = todoset!(projet)
    post "/api/v1/my/academy/tasks/lists", params: { project_id: projet.id, title: "Après" }, headers: ORIGINE
    assert_response :created
    assert_equal 1, projet.tools.where(kind: "todoset").count
    assert_equal racine.id, JSON.parse(response.body).dig("liste", "todoset_id")
  end

  test "nouvelle liste : sans titre, 422 et rien n'est créé, pas même l'outil" do
    vide = session!("Session vide", jour: Date.current + 20)
    post "/api/v1/my/academy/tasks/lists", params: { project_id: vide.id, title: "   " }, headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "title_required", JSON.parse(response.body).dig("error", "code")
    assert_nil Academio::SessionTasks.todoset(vide)
  end

  test "nouvelle liste : 404 hors de l'onglet (session fermée, autre hub), refus d'une autre origine, 403 sans la lentille" do
    vide = session!("Session vide", jour: Date.current + 20)
    fermee = session!("Session fermée", jour: Date.current + 5, membre: false)
    ailleurs = session!("Session catalane", jour: Date.current + 5, hub: @ailleurs)

    [ fermee, ailleurs ].each do |p|
      post "/api/v1/my/academy/tasks/lists", params: { project_id: p.id, title: "Intrusion" }, headers: ORIGINE
      assert_response :not_found
      assert_nil en_coulisse { Academio::SessionTasks.todoset(p) }
    end

    post "/api/v1/my/academy/tasks/lists", params: { project_id: vide.id, title: "Sans origine" }, headers: { "Origin" => "https://ailleurs.example" }
    assert_response :forbidden
    assert_nil Academio::SessionTasks.todoset(vide)

    sans_lentille!
    post "/api/v1/my/academy/tasks/lists", params: { project_id: vide.id, title: "x" }, headers: ORIGINE
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    assert_nil Academio::SessionTasks.todoset(vide)
  end

  # ── Documents ───────────────────────────────────────────────────────────

  test "documents : le coffre du projet du pôle Academy, et le dossier des formateur·rices" do
    maison = maison!
    coffre = en_coulisse { maison.install_tool!(kind: "vault", name: "Docs", creator: @autre).root_recording }
    d = lire("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal({ "id" => maison.id, "nom" => "Équipe Academy" }, d["projet"])
    assert_equal coffre.id, d["racine_id"]
    assert_nil d["absence"]
    assert_nil d["dossier_formateurs_id"], "une lecture ne crée pas le dossier"
    assert_equal "/app/academy/documents", d["onglets"].find { |o| o["cle"] == "documents" }["url"]

    dossier = Current.set(session: nil, user: @autre) { MySemisto::TrainerResources.new(@hub).ensure!(creator: @autre) }
    d = lire("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal dossier.id, d["dossier_formateurs_id"]
    assert_match(/formateur/, d["avis_formateurs"])
  end

  test "documents : l'absence dit laquelle (pas de projet, pas de coffre)" do
    d = lire("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal "no_project", d.dig("absence", "cle")
    assert_equal "Aucun projet du pôle Academy", d.dig("absence", "titre")
    assert_nil d["racine_id"]

    maison = maison!(membre: false)
    d = lire("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal "no_vault", d.dig("absence", "cle")
    assert_equal "Le projet Équipe Academy n'a pas d'outil Docs et fichiers", d.dig("absence", "titre")

    # Comme la v1 (`visible_recording!` sur `openable_recordings`) : un projet
    # du hub qui n'est pas une session s'ouvre en lecture à ses membres.
    coffre = en_coulisse { maison.install_tool!(kind: "vault", name: "Docs", creator: @autre).root_recording }
    d = lire("/api/v1/my/academy/documents")["academy_documents"]
    assert_nil d["absence"]
    assert_equal coffre.id, d["racine_id"]
  end

  test "documents : 403 sans la lentille" do
    sans_lentille!
    get "/api/v1/my/academy/documents"
    assert_response :forbidden
    post "/api/v1/my/academy/documents/dossier_formateurs", headers: ORIGINE
    assert_response :forbidden
  end

  # La v1 faisait naître le dossier « Espace formateur » en rendant la page (`Academio::DocumentsController#show`) pour quelqu'un
  # qui écrit dans le projet ; la page redirige maintenant vers l'écran React, qui fait ce geste par cette porte.
  test "documents : peut_ecrire dit si la personne écrit dans le projet du coffre" do
    maison = maison!
    en_coulisse { maison.install_tool!(kind: "vault", name: "Docs", creator: @autre) }
    assert_equal true, lire("/api/v1/my/academy/documents").dig("academy_documents", "peut_ecrire")

    ailleurs = en_coulisse do
      p = Project.create!(hub: @hub, name: "Autre équipe", kind: "circle", creator: @autre, pole: @pole, featured: true, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.install_tool!(kind: "vault", name: "Docs", creator: @autre)
      p
    end
    en_coulisse { maison.update!(featured: false) }
    d = lire("/api/v1/my/academy/documents")["academy_documents"]
    assert_equal ailleurs.id, d.dig("projet", "id")
    assert_equal false, d["peut_ecrire"], "tout projet se lit, seul·e un·e membre y écrit"
  end

  test "dossier des formateur·rices : une personne qui écrit le fait naître, une seule fois, dans le coffre du projet" do
    maison = maison!
    coffre = en_coulisse { maison.install_tool!(kind: "vault", name: "Docs", creator: @autre).root_recording }
    assert_nil MySemisto::TrainerResources.folder_for(@hub)

    assert_difference -> { coffre.children.where(recordable_type: "Vault").count }, 1 do
      post "/api/v1/my/academy/documents/dossier_formateurs", headers: ORIGINE
    end
    assert_response :created
    dossier = MySemisto::TrainerResources.folder_for(@hub)
    assert_equal dossier.id, JSON.parse(response.body)["dossier_formateurs_id"]
    assert_equal coffre.id, dossier.parent_id
    assert dossier.recordable.shared_with_trainers
    assert_equal @moi.id, dossier.creator_id

    assert_no_difference -> { Recording.count } do
      post "/api/v1/my/academy/documents/dossier_formateurs", headers: ORIGINE
    end
    assert_response :ok
    assert_equal dossier.id, JSON.parse(response.body)["dossier_formateurs_id"]
    assert_equal dossier.id, lire("/api/v1/my/academy/documents").dig("academy_documents", "dossier_formateurs_id")
  end

  test "dossier des formateur·rices : en lecture seule 403, sans coffre 404, en prise d'identité 403, et rien n'est créé" do
    maison = maison!(membre: false)
    post "/api/v1/my/academy/documents/dossier_formateurs", headers: ORIGINE
    assert_response :not_found, "sans outil Docs et fichiers"

    coffre = en_coulisse { maison.install_tool!(kind: "vault", name: "Docs", creator: @autre).root_recording }
    assert_no_difference -> { Recording.count } do
      post "/api/v1/my/academy/documents/dossier_formateurs", headers: ORIGINE
    end
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    assert_empty coffre.children.where(recordable_type: "Vault")

    maison.project_memberships.create!(user: @moi)
    @moi.update!(superadmin: true)
    InterfaceGrant.find_or_create_by!(user: @autre, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @hub.memberships.find_or_create_by!(user: @autre) { |m| m.role = "member" }
    post "/api/v1/network/impersonations", params: { user_id: @autre.id, hub_id: @hub.id }, as: :json, headers: ORIGINE
    assert_response :created
    assert_no_difference -> { Recording.count } do
      post "/api/v1/my/academy/documents/dossier_formateurs", headers: ORIGINE
    end
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
  end

  test "dossier des formateur·rices : un coffre d'un autre hub n'est jamais touché" do
    ailleurs_hub = @ailleurs
    pole = ailleurs_hub.tap(&:ensure_default_poles!).poles.find_by!(canonical_key: "academy")
    coffre = en_coulisse do
      projet = Project.create!(hub: ailleurs_hub, name: "Académie ailleurs", kind: "circle", creator: @autre, pole: pole, featured: true)
      projet.project_memberships.create!(user: @autre)
      projet.project_memberships.create!(user: @moi)
      projet.install_tool!(kind: "vault", name: "Docs", creator: @autre).root_recording
    end

    post "/api/v1/my/academy/documents/dossier_formateurs", headers: ORIGINE
    assert_response :not_found
    assert_empty coffre.children.where(recordable_type: "Vault")
  end

  # ── Réglages › Lieux ───────────────────────────────────────────────────

  test "lieux : les lieux du hub par nom, jamais ceux d'un autre hub" do
    @hub.training_locations.create!(name: "Verger du Nord", address: "Rue des Pommiers 1, 5000 Namur",
                                    description: "<p>Accès <b>PMR</b></p>", capacity: 24, has_accommodation: true, location_type: "Ferme")
    @hub.training_locations.create!(name: "Atelier", address: "")
    @ailleurs.training_locations.create!(name: "Masia catalane")

    l = lire("/api/v1/my/academy/settings/locations")["academy_locations"]
    assert_equal [ "Atelier", "Verger du Nord" ], l["lieux"].map { |x| x["nom"] }
    verger = l["lieux"].last
    assert_equal "Accès PMR", verger["description"]
    assert_equal 24, verger["capacite"]
    assert verger["hebergement"]
    assert_equal "Ferme", verger["type"]
    assert_equal "/app/academy/reglages/lieux/#{verger["id"]}", verger["url"]
    assert_nil l["lieux"].first["adresse"]
    assert_no_match(/Masia/, response.body)
    assert_equal [ [ "promo_codes", "Codes promo", "/app/academy/reglages/codes-promo" ], [ "gift_vouchers", "Bons-cadeaux", "/app/academy/gift-vouchers" ] ],
                 l["sous_onglets"].map { |o| o.values_at("cle", "libelle", "url") }
  end

  test "lieux : 403 sans la lentille" do
    sans_lentille!
    get "/api/v1/my/academy/settings/locations"
    assert_response :forbidden
  end

  # ── La fiche d'un lieu (écran v1 /academio/locations/:id/edit) ─────────────

  def projet_academy!(lieu)
    Project.create!(hub: @hub, name: "Session au verger", kind: "academy", creator: @moi, access: "invite_only", training_location: lieu)
  end

  test "fiche d'un lieu : les champs de la v1, les types du hub, le prix de la suppression" do
    taille = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    greffe = @hub.training_types.create!(name: "Greffe", color: "#22C55E")
    poda = @ailleurs.training_types.create!(name: "Poda", color: "#3B82F6")
    lieu = @hub.training_locations.create!(name: "Verger du Nord", address: "Rue des Pommiers 1", capacity: 24, has_accommodation: true,
                                           location_type: "Ferme", country: "Belgique", latitude: 50.4669, website_url: "https://exemple.org",
                                           description: "Accès PMR", photo_gallery: "https://exemple.org/a.jpg\nhttps://exemple.org/b.jpg",
                                           compatible_training_type_ids: [ taille.id ])
    # Une donnée ancienne qui pointe vers un type d'un autre hub (la validation
    # l'interdit désormais) : la fiche ne la rend pas.
    lieu.update_column(:compatible_training_type_ids, [ taille.id, poda.id ])
    projet_academy!(lieu)

    f = lire("/api/v1/my/academy/settings/locations/#{lieu.id}")["academy_location"]
    l = f["lieu"]
    assert_equal [ "Verger du Nord", "Ferme", "Rue des Pommiers 1", 24, "Belgique", true, "https://exemple.org", "Accès PMR" ],
                 l.values_at("nom", "type", "adresse", "capacite", "pays", "hebergement", "site_web", "description")
    assert_equal "50.4669", l["latitude"].to_f.round(4).to_s
    assert_nil l["longitude"]
    assert_equal [ "https://exemple.org/a.jpg", "https://exemple.org/b.jpg" ], l["galerie"]
    assert_equal [ taille.id ], l["types_compatibles"], "un type d'un autre hub ne revient pas"
    assert_equal [ "Greffe", "Taille" ], f["types"].map { |t| t["nom"] }
    assert_equal({ "id" => greffe.id, "nom" => "Greffe", "couleur" => "#22C55E" }, f["types"].first)
    assert_equal 1, f["sessions_rattachees"]
    assert_equal [ "promo_codes", "gift_vouchers" ], f["sous_onglets"].map { |o| o["cle"] }
    assert_no_match(/Poda/, response.body)
  end

  test "fiche d'un lieu : l'écran écrit et supprime par les portes existantes" do
    taille = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    lieu = @hub.training_locations.create!(name: "Verger du Nord", capacity: 24)
    origine = { "Origin" => "http://www.example.com" }
    patch "/api/v1/academio/locations/#{lieu.id}", headers: origine, as: :json, params: {
      name: "Verger du Sud", location_type: "Ferme", address: "", capacity: nil, country: "", has_accommodation: true,
      latitude: "50.1", longitude: "", website_url: "", description: "", photo_gallery: "https://exemple.org/c.jpg\n\n",
      compatible_training_type_ids: [ taille.id ]
    }
    assert_response :success
    lieu.reload
    assert_equal "Verger du Sud", lieu.name
    assert_nil lieu.capacity
    assert_equal [ "https://exemple.org/c.jpg" ], lieu.photo_gallery
    assert_equal [ taille.id ], lieu.compatible_training_type_ids

    projet = projet_academy!(lieu)
    delete "/api/v1/academio/locations/#{lieu.id}", headers: origine
    assert_response :no_content
    assert_nil projet.reload.training_location_id, "comme en v1, les sessions perdent leur lieu"
  end

  test "fiche d'un lieu : l'API refuse une coordonnée qui n'est pas un décimal ou sort de ses bornes, et un type d'un autre hub" do
    lieu = @hub.training_locations.create!(name: "Verger du Nord", latitude: 50.4669, longitude: 4.8675)
    poda = @ailleurs.training_types.create!(name: "Poda", color: "#3B82F6")
    origine = { "Origin" => "http://www.example.com" }
    [ { latitude: "abc" }, { latitude: "50,4" }, { latitude: "90.5" }, { longitude: "-180.1" }, { compatible_training_type_ids: [ poda.id ] } ].each do |champs|
      patch "/api/v1/academio/locations/#{lieu.id}", headers: origine, as: :json, params: champs
      assert_response :unprocessable_content, champs.inspect
      lieu.reload
      assert_equal [ 50.4669, 4.8675 ], [ lieu.latitude.to_f, lieu.longitude.to_f ], champs.inspect
      assert_empty lieu.compatible_training_type_ids, champs.inspect
    end
    patch "/api/v1/academio/locations/#{lieu.id}", headers: origine, as: :json, params: { compatible_training_type_ids: [ poda.id ] }
    assert_match(/Types d'activité adaptés doivent être des types d'activité de ce hub/, response.body)

    patch "/api/v1/academio/locations/#{lieu.id}", headers: origine, as: :json, params: { latitude: "-12.5", longitude: "" }
    assert_response :success
    assert_equal [ -12.5, nil ], [ lieu.reload.latitude.to_f, lieu.longitude ]

    # Un id resté d'un type supprimé depuis ne bloque pas l'enregistrement.
    taille = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    lieu.update!(compatible_training_type_ids: [ taille.id ])
    taille.destroy!
    patch "/api/v1/academio/locations/#{lieu.id}", headers: origine, as: :json, params: { name: "Verger" }
    assert_response :success

    # Une coordonnée hors bornes déjà en base (la v1 ne bornait pas) ne bloque
    # pas un enregistrement qui ne la change pas, ni en v2 ni depuis l'écran v1.
    lieu.update_columns(latitude: 450.5)
    patch "/api/v1/academio/locations/#{lieu.id}", headers: origine, as: :json, params: { name: "Verger Q", latitude: "450.5" }
    assert_response :success
    assert_equal "Verger Q", lieu.reload.name
    patch "/api/v1/academio/locations/#{lieu.id}", headers: origine, as: :json, params: { latitude: "451" }
    assert_response :unprocessable_content
  end

  test "fiche d'un lieu : un lieu d'un autre hub n'existe pas (404), ni à lire ni à écrire ; 403 sans la lentille" do
    ailleurs = @ailleurs.training_locations.create!(name: "Masia catalane")
    get "/api/v1/my/academy/settings/locations/#{ailleurs.id}"
    assert_response :not_found
    assert_no_match(/Masia/, response.body)
    patch "/api/v1/academio/locations/#{ailleurs.id}", headers: { "Origin" => "http://www.example.com" }, as: :json, params: { name: "Pris" }
    assert_response :not_found
    assert_equal "Masia catalane", ailleurs.reload.name

    lieu = @hub.training_locations.create!(name: "Verger du Nord")
    sans_lentille!
    get "/api/v1/my/academy/settings/locations/#{lieu.id}"
    assert_response :forbidden
    assert_no_match(/Verger/, response.body)
  end
end
