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
    memberships(:one_wallonie).update!(role: "member") # un admin du hub, lui, voit tout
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
    hiver = t["projets"].second
    assert_equal "Taille d'hiver", hiver["nom"]
    assert_equal (Date.current + 10).iso8601, hiver["du"]
    assert_equal [ "Réserver la salle de Taille d'hiver" ], hiver.dig("todoset", "libres", "taches").map { |x| x["title"] }
    assert_equal @hub.id, hiver.dig("projet", "hub_id")
    assert_equal false, hiver.dig("projet", "read_only")
    assert_equal "Ouvrir le projet", t["projets"].first.dig("ouvrir", "libelle")
    assert_equal "/app/projets/#{maison.id}/taches", t["projets"].first.dig("ouvrir", "url")
    assert_nil t["projets"].first["du"], "le projet du pôle n'a pas de dates de session"
    assert_equal({ "miennes" => false, "session_id" => nil }, t["filtre"])
    assert_includes t["personnes"].map { |p| p["id"] }, @autre.id
    assert_equal "/app/academy/taches", t["onglets"].find { |o| o["cle"] == "tasks" }["url"]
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
    assert_equal "/academio/locations/#{verger["id"]}/edit", verger["url"]
    assert_nil l["lieux"].first["adresse"]
    assert_no_match(/Masia/, response.body)
    assert_equal [ [ "locations", "Lieux", "/app/academy/reglages/lieux" ], [ "promo_codes", "Codes promo", "/app/academy/reglages/codes-promo" ] ],
                 l["sous_onglets"].map { |o| o.values_at("cle", "libelle", "url") }
  end

  test "lieux : 403 sans la lentille" do
    sans_lentille!
    get "/api/v1/my/academy/settings/locations"
    assert_response :forbidden
  end
end
