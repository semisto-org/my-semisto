require "test_helper"

# v2, la liste des projets de la couche perso (GET /api/v1/my/projects). Ce que
# ce banc gèle :
# - « Mes projets » (par défaut) = ceux dont je suis membre, tous mes hubs ;
# - « Tous les projets » = tout ce que je peux lire, en lecture seule là où je
#   ne peux pas écrire ; jamais un projet sur invitation dont je ne suis pas ;
# - ni corbeille ni gabarit ; l'archivé reste, marqué ;
# - l'épingle, le pôle, le point « nouveau » (un autre a agi depuis ma visite) ;
# - rien d'un hub dont je ne suis pas membre.
class ApiMyProjectsTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, écrit partout
    @orchard = project("Verger", member: true)
    sign_in_as @me
  end

  def project(name, member: false, hub: @hub, **attrs)
    p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, **attrs)
    p.project_memberships.create!(user: @me) if member
    p.project_memberships.create!(user: @other_one)
    p
  end

  def read(params = {})
    get "/api/v1/my/projects", params: params
    assert_response :success
    JSON.parse(response.body)["my_projects"]
  end

  def names(body) = body["projects"].map { _1["name"] }

  test "mes projets par défaut : ceux dont je suis membre, avec mes hubs" do
    project("Ouvert à tous", access: "all_access")
    body = read
    assert_equal "mine", body["view"]
    assert_includes names(body), "Verger"
    assert_not_includes names(body), "Ouvert à tous"
    v = body["projects"].find { _1["name"] == "Verger" }
    assert v["member"]
    assert_not v["read_only"]
    assert_equal @hub.id, v["hub_id"]
    assert_includes body["hubs"].map { _1["id"] }, @hub.id
  end

  test "tous les projets : l'invitation des autres en lecture seule, jamais la session Academy fermée, les miens d'abord" do
    project("Ouvert à tous", access: "all_access")
    project("Standard lisible", access: "invite_only")
    session = project("Session fermée", kind: "academy", access: "invite_only")
    body = read(view: "tous")
    assert_includes names(body), "Ouvert à tous"
    assert_not body["projects"].find { _1["name"] == "Ouvert à tous" }["read_only"]
    readable = body["projects"].find { _1["name"] == "Standard lisible" }
    assert readable["read_only"], "un projet sur invitation se lit sans s'écrire"
    assert_not readable["member"]
    assert_not_includes names(body), session.name
    assert body["projects"].first["member"], "mes projets passent devant, comme l'annuaire v1"
  end

  test "un admin du hub lit et écrit partout, session Academy comprise" do
    memberships(:one_wallonie).update!(role: "admin")
    project("Standard fermé", access: "invite_only")
    project("Session fermée", kind: "academy", access: "invite_only")
    body = read(view: "tous")
    %w[Standard\ fermé Session\ fermée].each do |name|
      row = body["projects"].find { _1["name"] == name }
      assert row, "#{name} doit être listé pour un admin"
      assert_not row["read_only"]
    end
  end

  test "ni corbeille ni gabarit ; l'archivé reste, marqué" do
    project("Jeté", member: true).update_columns(status: "trashed")
    project("Gabarit", member: true, is_template: true)
    project("Rangé", member: true).update!(status: "archived")
    body = read
    assert_not_includes names(body), "Jeté"
    assert_not_includes names(body), "Gabarit"
    assert body["projects"].find { _1["name"] == "Rangé" }["archived"]
  end

  test "épingle, pôle, membres et dernière activité" do
    ProjectMembership.star_project!(project: @orchard, user: @me, starred: true)
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    @orchard.update!(pole: academy)

    v = read["projects"].find { _1["name"] == "Verger" }
    assert v["starred"]
    assert_equal "academy", v["pole"]["key"]
    assert_equal "Academy", v["pole"]["label"]
    assert_equal 2, v["members_total"]
    assert_includes v["members"].map { _1["name"] }, @other_one.display_name
    assert v["last_activity"].present?
  end

  test "le dossier où le projet est rangé (le geste « Ranger dans… » part de là)" do
    folder = @hub.folders.create!(name: "Chantiers")
    @orchard.update!(folder: folder)
    row = read["projects"].find { _1["name"] == "Verger" }
    assert_equal folder.id, row["folder_id"]
    @orchard.update!(folder: nil)
    assert_nil read["projects"].find { _1["name"] == "Verger" }["folder_id"]
  end

  test "le point nouveau : un autre a agi depuis ma dernière visite, pas moi" do
    ProjectVisit.touch_visit(user: @me, project: @orchard)
    assert_not read["projects"].find { _1["name"] == "Verger" }["new_item"]

    travel 1.minute do
      Event.create!(bucket: @orchard, actor: @me, action: "updated", target: @orchard)
      assert_not read["projects"].find { _1["name"] == "Verger" }["new_item"], "ma propre action n'allume rien"
      Event.create!(bucket: @orchard, actor: @other_one, action: "updated", target: @orchard)
      assert read["projects"].find { _1["name"] == "Verger" }["new_item"]
    end
  end

  test "le point nouveau s'éteint aussi quand j'ouvre un élément du projet" do
    ProjectVisit.touch_visit(user: @me, project: @orchard)
    agenda = @orchard.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    travel 1.minute do
      Event.create!(bucket: @orchard, actor: @other_one, action: "updated", target: @orchard)
      assert read["projects"].find { _1["name"] == "Verger" }["new_item"]
    end
    travel 2.minutes do
      RecordingVisit.touch_visit(user: @me, recording: agenda)
      assert_not read["projects"].find { _1["name"] == "Verger" }["new_item"]
    end
  end

  test "rien d'un hub dont je ne suis pas membre" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    Current.set(user: @other_one, hub: elsewhere) do
      p = Project.create!(hub: elsewhere, name: "Ailleurs", kind: "circle", creator: @other_one, access: "all_access")
      p.project_memberships.create!(user: @me)
    end
    body = read(view: "tous")
    assert_not_includes names(body), "Ailleurs"
    assert_not_includes body["hubs"].map { _1["id"] }, elsewhere.id
  end

  test "une vue inconnue retombe sur mes projets" do
    assert_equal "mine", read(view: "n-importe")["view"]
  end

  # ── L'annuaire des projets (`projects#directory` en v1) : dossiers, types, badges ──────────────

  test "les dossiers et les types de l'annuaire : l'ordre posé à la main, le type de chaque projet, tous les types dans l'ordre de Project::KINDS" do
    second = @hub.folders.create!(name: "Second", icon: "🌳", position: 2)
    first = @hub.folders.create!(name: "Premier", position: 1)
    empty = @hub.folders.create!(name: "Dossier vide")
    @orchard.update!(folder: second)
    design = project("Jardin", member: true, kind: "design")
    body = read(view: "tous")
    order = Folder.where(hub: @hub).ordered.pluck(:id)
    assert_operator order.index(first.id), :<, order.index(second.id), "l'ordre posé à la main"
    assert_equal order, body["folders"].select { _1["hub_id"] == @hub.id }.map { _1["id"] }, "l'ordre de Folder.ordered, tous les dossiers"
    assert_includes body["folders"].map { _1["id"] }, empty.id
    assert_equal({ "id" => second.id, "hub_id" => @hub.id, "name" => "Second", "icon" => "🌳" }, body["folders"].find { _1["id"] == second.id })
    assert_equal Project::KINDS, body["types"].map { _1["key"] }
    assert_equal "Standard", body["types"].find { _1["key"] == "circle" }["label"]
    rows = body["projects"].to_h { [ _1["name"], _1 ] }
    assert_equal second.id, rows["Verger"]["folder_id"]
    assert_equal "design", rows["Jardin"]["kind_key"]
    assert_nil rows["Jardin"]["folder_id"]
    assert_not_nil design
  end

  test "le dossier d'un autre hub n'est jamais dans la liste" do
    elsewhere = hubs(:catalunya)
    elsewhere.folders.create!(name: "Dossier catalan")
    memberships(:one_catalunya).delete
    folder_names = read(view: "tous")["folders"].map { _1["name"] }
    assert_not_includes folder_names, "Dossier catalan"
  end

  test "un nom de dossier ne fuit pas : celui qui ne porte que des projets que je ne lis pas n'est pas envoyé, un dossier vide si" do
    session = @hub.folders.create!(name: "Dossier des sessions fermées")
    project("Session fermée", kind: "academy", access: "invite_only").update!(folder: session)
    empty = @hub.folders.create!(name: "Dossier vide")
    mixed = @hub.folders.create!(name: "Dossier mixte")
    project("Fermé mixte", access: "invite_only").update!(folder: mixed)
    project("Ouvert mixte", access: "all_access").update!(folder: mixed)
    folder_names = read(view: "tous")["folders"].map { _1["name"] }
    assert_not_includes folder_names, "Dossier des sessions fermées"
    assert_includes folder_names, empty.name
    assert_includes folder_names, mixed.name

    memberships(:one_wallonie).update_column(:projects_access, "own")
    private = @hub.folders.create!(name: "Dossier réservé")
    project("Réservé aux autres", access: "invite_only").update!(folder: private)
    own_names = read(view: "tous")["folders"].map { _1["name"] }
    assert_not_includes own_names, "Dossier réservé"
    assert_includes own_names, empty.name
  end

  test "le badge de l'annuaire : ouvert à tous se lit sur le projet, le membre aussi, l'archivé aussi" do
    project("Place du village", access: "all_access")
    project("Réservé", access: "invite_only")
    project("Rangé", member: true).update!(status: "archived")
    rows = read(view: "tous")["projects"].to_h { [ _1["name"], _1 ] }
    assert rows["Place du village"]["opened"]
    assert_not rows["Place du village"]["member"]
    assert_not rows["Réservé"]["opened"]
    assert rows["Réservé"]["read_only"]
    assert rows["Verger"]["member"]
    assert rows["Rangé"]["archived"]
  end

  # ── L'accueil de la v1 (`projects#index`) : QG, mis en avant, personnes actives, modèles ────────

  def accueil(params = {}) = read(params)["home"]

  test "l'accueil : le QG du hub, même quand je n'en suis pas membre, jamais dans mes projets sans l'être" do
    hq = @hub.ensure_hq!(@other_one)
    body = read
    assert_equal [ hq.id ], body["home"]["qg"].map { _1["id"] }
    assert body["home"]["qg"].first["hq"]
    assert_not_includes names(body), hq.name
  end

  test "l'accueil : les projets mis en avant que je vois, pas le QG, pas ceux sur invitation que je n'ai pas, pas les archivés" do
    visible = project("Academy", access: "all_access", featured: true)
    project("Secret", access: "invite_only", featured: true)
    project("Ancien pôle", access: "all_access", featured: true).update!(status: "archived")
    project("Ordinaire", access: "all_access")
    hq = @hub.ensure_hq!(@other_one)
    hq.update_columns(featured: true)
    put = accueil["featured"]
    assert_equal [ visible.id ], put.map { _1["id"] }
    assert put.first["featured"]
    assert_not_includes put.map { _1["id"] }, hq.id
  end

  test "l'accueil : les personnes actives des dernières 24 h, dans mes projets seulement, douze au plus avec le total vrai" do
    open = project("Place du village", access: "all_access")
    secret = project("Secret", access: "invite_only")
    Event.create!(bucket: open, actor: @other_one, action: "updated", target: open)
    Event.create!(bucket: secret, actor: @me, action: "updated", target: secret)
    former = Event.create!(bucket: open, actor: @me, action: "updated", target: open)
    former.update_columns(created_at: 2.days.ago)
    active = accueil["active"]
    assert_equal 1, active.size
    assert_equal @hub.id, active.first["hub_id"]
    assert_equal 1, active.first["total"]
    assert_equal [ @other_one.id ], active.first["people"].map { _1["id"] }
  end

  test "l'accueil : récemment visités, du plus récent au plus ancien, sans étoilés, sans projet jamais ouvert ni sur invitation fermé" do
    first = project("Premier", member: true, access: "all_access")
    second = project("Second", member: true, access: "all_access")
    star = project("Étoilé", member: true, access: "all_access")
    project("Jamais ouvert", member: true, access: "all_access")
    secret = project("Secret", access: "invite_only")
    ProjectVisit.create!(user: @me, project: first, visited_at: 3.days.ago)
    ProjectVisit.create!(user: @me, project: second, visited_at: 1.hour.ago)
    ProjectVisit.create!(user: @me, project: star, visited_at: 1.minute.ago)
    ProjectVisit.create!(user: @me, project: secret, visited_at: 1.minute.ago)
    ProjectMembership.star_project!(project: star, user: @me, starred: true)
    recent = accueil["recent"]
    assert_equal [ second.id, first.id ], recent.map { _1["id"] }
    assert_equal({ "id" => second.id, "name" => "Second", "hub_id" => @hub.id }, recent.first)
  end

  test "l'accueil : rien de visité, pas de rangée" do
    project("Neuf", member: true, access: "all_access")
    assert_equal [], accueil["recent"]
  end

  test "l'accueil : personne n'a bougé, la liste est vide" do
    assert_equal [], accueil["active"]
  end

  test "l'accueil : les modèles actifs de mes hubs, jamais un modèle archivé ni d'un hub dont je ne suis pas" do
    template = project("Modèle verger", is_template: true)
    project("Modèle archivé", is_template: true, status: "archived")
    elsewhere = hubs(:catalunya)
    catalan = Project.create!(hub: elsewhere, name: "Modèle catalan", kind: "circle", creator: @other_one, is_template: true)
    templates = accueil["templates"]
    assert_includes templates, { "id" => template.id, "name" => "Modèle verger", "hub_id" => @hub.id }
    assert_includes templates.map { _1["id"] }, catalan.id # je suis membre du hub catalan : il est le mien
    assert_not_includes templates.map { _1["name"] }, "Modèle archivé"
    memberships(:one_catalunya).delete
    assert_not_includes accueil["templates"].map { _1["id"] }, catalan.id
  end

  test "l'accueil : un projet que je ne peux pas ouvrir (invitation, hub étranger) n'y est jamais, et un gabarit n'est ni QG ni mis en avant" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    Current.set(user: @other_one, hub: elsewhere) do
      Project.create!(hub: elsewhere, name: "Pôle étranger", kind: "circle", creator: @other_one, access: "all_access", featured: true)
    end
    project("Modèle en avant", is_template: true, featured: true)
    ids_names = accueil["featured"].map { _1["name"] }
    assert_not_includes ids_names, "Pôle étranger"
    assert_not_includes ids_names, "Modèle en avant"
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/projects"
    assert_response :unauthorized
  end
  # ── « Nouveau projet » (GET /api/v1/my/projects/new) ─────────────────────

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  # Le hub du formulaire est le hub courant : celui de la session, ou X-Hub-Id.
  def form
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    JSON.parse(response.body)["new_project"]
  end

  test "nouveau projet : les types du formulaire v1, sans Formation ni QG" do
    f = form
    assert_equal({ "id" => @hub.id, "name" => @hub.name }, f["hub"])
    assert_equal Project::FORM_KINDS, f["types"].map { _1["value"] }
    assert_equal "Standard", f["types"].find { _1["value"] == "circle" }["label"]
    assert_not_includes f["types"].map { _1["value"] }, "academy"
    assert_equal "circle", f["default_type"]
    assert_equal %w[design], f["types_with_timesheets"]
  end

  test "nouveau projet : le picker du hub, le calendrier toujours installé sans se choisir" do
    f = form
    kinds = f["tools"].map { _1["kind"] }
    assert_equal Project.pickable_tools(@hub).keys - Tool::OFF_TAB_KINDS, kinds
    assert_not_includes kinds, "schedule"
    assert_equal %w[schedule], f["always_tools"]
    assert_equal "Tableau de messages", f["tools"].find { _1["kind"] == "message_board" }["label"]

    @hub.update!(disabled_tools: %w[message_board])
    assert_not_includes form["tools"].map { _1["kind"] }, "message_board"
  end

  test "nouveau projet : les modèles actifs du hub courant, jamais ceux d'un autre hub" do
    template = project("Modèle verger", is_template: true)
    project("Modèle archivé", is_template: true, status: "archived")
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Modèle catalan", kind: "circle", creator: @other_one, is_template: true)
    f = form
    assert_equal [ { "id" => template.id, "name" => "Modèle verger" } ], f["templates"]
    assert_not_includes f["templates"].map { _1["id"] }, elsewhere.id
  end

  test "nouveau projet : un membre crée, avec timesheets et outils choisis, et devient membre" do
    post "/api/v1/projects", params: { name: "Haie fruitière", kind: "design", time_tracking_enabled: true, tools: %w[todoset vault] },
                             headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s)
    assert_response :created
    p = @hub.projects.find_by!(name: "Haie fruitière")
    assert p.time_tracking_enabled?
    assert p.members.include?(@me)
    assert_includes p.tools.map(&:kind), "todoset"
    assert_not_includes p.tools.map(&:kind), "message_board"
  end

  test "nouveau projet depuis un modèle : un membre l'instancie, un modèle d'un autre hub est un 404" do
    template = project("Modèle verger", is_template: true)
    post "/api/v1/projects/from_template", params: { template_id: template.id, name: "Verger de Ciney" },
                                           headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s)
    assert_response :created
    assert_equal "Verger de Ciney", JSON.parse(response.body)["project"]["name"]

    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Modèle catalan", kind: "circle", creator: @other_one, is_template: true)
    post "/api/v1/projects/from_template", params: { template_id: elsewhere.id, name: "Fuite" },
                                           headers: ORIGIN.merge("X-Hub-Id" => @hub.id.to_s)
    assert_response :not_found
  end

  test "depuis un modèle : un template_id qui n'est pas un identifiant est un 404, un nom qui n'est pas un texte est refusé" do
    template = project("Modèle verger", is_template: true)
    header = ORIGIN.merge("X-Hub-Id" => @hub.id.to_s)
    assert_no_difference -> { Project.count } do
      post "/api/v1/projects/from_template", params: { template_id: [ template.id ], name: "Tableau" }, headers: header, as: :json
      assert_response :not_found
      post "/api/v1/projects/from_template", params: { template_id: { id: template.id }, name: "Objet" }, headers: header, as: :json
      assert_response :not_found
      post "/api/v1/projects/from_template", params: { template_id: template.id, name: { a: 1 } }, headers: header, as: :json
      assert_response :unprocessable_content
      post "/api/v1/projects/from_template", params: { template_id: template.id, name: [ "x" ] }, headers: header, as: :json
      assert_response :unprocessable_content
    end
    post "/api/v1/projects/from_template", params: { template_id: template.id }, headers: header, as: :json
    assert_response :created
    assert_equal "Modèle verger (copie)", JSON.parse(response.body)["project"]["name"]
  end

  test "une formation ne se crée que par qui porte Academy, comme en v1" do
    header = ORIGIN.merge("X-Hub-Id" => @hub.id.to_s)
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    assert_no_difference -> { Project.count } do
      post "/api/v1/projects", params: { name: "Session", kind: "academy" }, headers: header, as: :json
    end
    assert_response :forbidden
    assert_equal "academy_from_academy", JSON.parse(response.body).dig("error", "code")

    InterfaceGrant.create!(user: @me, hub: @hub, interface: "academio", granted_by: @me)
    post "/api/v1/projects", params: { name: "Session", kind: "academy" }, headers: header, as: :json
    assert_response :created
  end

  test "nouveau projet : sans session, 401" do
    sign_out
    get "/api/v1/my/projects/new"
    assert_response :unauthorized
  end
end
