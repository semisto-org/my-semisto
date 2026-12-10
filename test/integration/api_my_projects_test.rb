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
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, écrit partout
    @verger = projet("Verger", membre: true)
    sign_in_as @moi
  end

  def projet(nom, membre: false, hub: @hub, **attrs)
    p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, **attrs)
    p.project_memberships.create!(user: @moi) if membre
    p.project_memberships.create!(user: @autre)
    p
  end

  def lire(params = {})
    get "/api/v1/my/projects", params: params
    assert_response :success
    JSON.parse(response.body)["my_projects"]
  end

  def noms(corps) = corps["projets"].map { _1["name"] }

  test "mes projets par défaut : ceux dont je suis membre, avec mes hubs" do
    projet("Ouvert à tous", access: "all_access")
    corps = lire
    assert_equal "miens", corps["vue"]
    assert_includes noms(corps), "Verger"
    assert_not_includes noms(corps), "Ouvert à tous"
    v = corps["projets"].find { _1["name"] == "Verger" }
    assert v["member"]
    assert_not v["read_only"]
    assert_equal @hub.id, v["hub_id"]
    assert_includes corps["hubs"].map { _1["id"] }, @hub.id
  end

  test "tous les projets : l'invitation des autres en lecture seule, jamais la session Academy fermée, les miens d'abord" do
    projet("Ouvert à tous", access: "all_access")
    projet("Standard lisible", access: "invite_only")
    session = projet("Session fermée", kind: "academy", access: "invite_only")
    corps = lire(vue: "tous")
    assert_includes noms(corps), "Ouvert à tous"
    assert_not corps["projets"].find { _1["name"] == "Ouvert à tous" }["read_only"]
    lisible = corps["projets"].find { _1["name"] == "Standard lisible" }
    assert lisible["read_only"], "un projet sur invitation se lit sans s'écrire"
    assert_not lisible["member"]
    assert_not_includes noms(corps), session.name
    assert corps["projets"].first["member"], "mes projets passent devant, comme l'annuaire v1"
  end

  test "un admin du hub lit et écrit partout, session Academy comprise" do
    memberships(:one_wallonie).update!(role: "admin")
    projet("Standard fermé", access: "invite_only")
    projet("Session fermée", kind: "academy", access: "invite_only")
    corps = lire(vue: "tous")
    %w[Standard\ fermé Session\ fermée].each do |nom|
      ligne = corps["projets"].find { _1["name"] == nom }
      assert ligne, "#{nom} doit être listé pour un admin"
      assert_not ligne["read_only"]
    end
  end

  test "ni corbeille ni gabarit ; l'archivé reste, marqué" do
    projet("Jeté", membre: true).update_columns(status: "trashed")
    projet("Gabarit", membre: true, is_template: true)
    projet("Rangé", membre: true).update!(status: "archived")
    corps = lire
    assert_not_includes noms(corps), "Jeté"
    assert_not_includes noms(corps), "Gabarit"
    assert corps["projets"].find { _1["name"] == "Rangé" }["archived"]
  end

  test "épingle, pôle, membres et dernière activité" do
    ProjectMembership.etoiler!(project: @verger, user: @moi, starred: true)
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    @verger.update!(pole: academy)

    v = lire["projets"].find { _1["name"] == "Verger" }
    assert v["starred"]
    assert_equal "academy", v["pole"]["key"]
    assert_equal "Academy", v["pole"]["label"]
    assert_equal 2, v["membres_total"]
    assert_includes v["membres"].map { _1["name"] }, @autre.display_name
    assert v["derniere_activite"].present?
  end

  test "le dossier où le projet est rangé (le geste « Ranger dans… » part de là)" do
    dossier = @hub.folders.create!(name: "Chantiers")
    @verger.update!(folder: dossier)
    ligne = lire["projets"].find { _1["name"] == "Verger" }
    assert_equal dossier.id, ligne["folder_id"]
    @verger.update!(folder: nil)
    assert_nil lire["projets"].find { _1["name"] == "Verger" }["folder_id"]
  end

  test "le point nouveau : un autre a agi depuis ma dernière visite, pas moi" do
    ProjectVisit.touch_visit(user: @moi, project: @verger)
    assert_not lire["projets"].find { _1["name"] == "Verger" }["nouveau"]

    travel 1.minute do
      Event.create!(bucket: @verger, actor: @moi, action: "updated", target: @verger)
      assert_not lire["projets"].find { _1["name"] == "Verger" }["nouveau"], "ma propre action n'allume rien"
      Event.create!(bucket: @verger, actor: @autre, action: "updated", target: @verger)
      assert lire["projets"].find { _1["name"] == "Verger" }["nouveau"]
    end
  end

  test "le point nouveau s'éteint aussi quand j'ouvre un élément du projet" do
    ProjectVisit.touch_visit(user: @moi, project: @verger)
    agenda = @verger.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    travel 1.minute do
      Event.create!(bucket: @verger, actor: @autre, action: "updated", target: @verger)
      assert lire["projets"].find { _1["name"] == "Verger" }["nouveau"]
    end
    travel 2.minutes do
      RecordingVisit.touch_visit(user: @moi, recording: agenda)
      assert_not lire["projets"].find { _1["name"] == "Verger" }["nouveau"]
    end
  end

  test "rien d'un hub dont je ne suis pas membre" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    Current.set(user: @autre, hub: ailleurs) do
      p = Project.create!(hub: ailleurs, name: "Ailleurs", kind: "circle", creator: @autre, access: "all_access")
      p.project_memberships.create!(user: @moi)
    end
    corps = lire(vue: "tous")
    assert_not_includes noms(corps), "Ailleurs"
    assert_not_includes corps["hubs"].map { _1["id"] }, ailleurs.id
  end

  test "une vue inconnue retombe sur mes projets" do
    assert_equal "miens", lire(vue: "n-importe")["vue"]
  end

  test "sans session : 401" do
    delete session_path
    get "/api/v1/my/projects"
    assert_response :unauthorized
  end
  # ── « Nouveau projet » (GET /api/v1/my/projects/new) ─────────────────────

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  # Le hub du formulaire est le hub courant : celui de la session, ou X-Hub-Id.
  def formulaire
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    JSON.parse(response.body)["new_project"]
  end

  test "nouveau projet : les types du formulaire v1, sans Formation ni QG" do
    f = formulaire
    assert_equal({ "id" => @hub.id, "name" => @hub.name }, f["hub"])
    assert_equal Project::FORM_KINDS, f["types"].map { _1["value"] }
    assert_equal "Standard", f["types"].find { _1["value"] == "circle" }["label"]
    assert_not_includes f["types"].map { _1["value"] }, "academy"
    assert_equal "circle", f["type_par_defaut"]
    assert_equal %w[design], f["types_avec_timesheets"]
  end

  test "nouveau projet : le picker du hub, le calendrier toujours installé sans se choisir" do
    f = formulaire
    kinds = f["outils"].map { _1["kind"] }
    assert_equal Project.pickable_tools(@hub).keys - Tool::OFF_TAB_KINDS, kinds
    assert_not_includes kinds, "schedule"
    assert_equal %w[schedule], f["outils_toujours"]
    assert_equal "Tableau de messages", f["outils"].find { _1["kind"] == "message_board" }["label"]

    @hub.update!(disabled_tools: %w[message_board])
    assert_not_includes formulaire["outils"].map { _1["kind"] }, "message_board"
  end

  test "nouveau projet : les modèles actifs du hub courant, jamais ceux d'un autre hub" do
    modele = projet("Modèle verger", is_template: true)
    projet("Modèle archivé", is_template: true, status: "archived")
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Modèle catalan", kind: "circle", creator: @autre, is_template: true)
    f = formulaire
    assert_equal [ { "id" => modele.id, "name" => "Modèle verger" } ], f["modeles"]
    assert_not_includes f["modeles"].map { _1["id"] }, ailleurs.id
  end

  test "nouveau projet : un membre crée, avec timesheets et outils choisis, et devient membre" do
    post "/api/v1/projects", params: { name: "Haie fruitière", kind: "design", time_tracking_enabled: true, tools: %w[todoset vault] },
                             headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s)
    assert_response :created
    p = @hub.projects.find_by!(name: "Haie fruitière")
    assert p.time_tracking_enabled?
    assert p.members.include?(@moi)
    assert_includes p.tools.map(&:kind), "todoset"
    assert_not_includes p.tools.map(&:kind), "message_board"
  end

  test "nouveau projet depuis un modèle : un membre l'instancie, un modèle d'un autre hub est un 404" do
    modele = projet("Modèle verger", is_template: true)
    post "/api/v1/projects/from_template", params: { template_id: modele.id, name: "Verger de Ciney" },
                                           headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s)
    assert_response :created
    assert_equal "Verger de Ciney", JSON.parse(response.body)["project"]["name"]

    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Modèle catalan", kind: "circle", creator: @autre, is_template: true)
    post "/api/v1/projects/from_template", params: { template_id: ailleurs.id, name: "Fuite" },
                                           headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s)
    assert_response :not_found
  end

  test "depuis un modèle : un template_id qui n'est pas un identifiant est un 404, un nom qui n'est pas un texte est refusé" do
    modele = projet("Modèle verger", is_template: true)
    entete = ORIGINE.merge("X-Hub-Id" => @hub.id.to_s)
    assert_no_difference -> { Project.count } do
      post "/api/v1/projects/from_template", params: { template_id: [ modele.id ], name: "Tableau" }, headers: entete, as: :json
      assert_response :not_found
      post "/api/v1/projects/from_template", params: { template_id: { id: modele.id }, name: "Objet" }, headers: entete, as: :json
      assert_response :not_found
      post "/api/v1/projects/from_template", params: { template_id: modele.id, name: { a: 1 } }, headers: entete, as: :json
      assert_response :unprocessable_content
      post "/api/v1/projects/from_template", params: { template_id: modele.id, name: [ "x" ] }, headers: entete, as: :json
      assert_response :unprocessable_content
    end
    post "/api/v1/projects/from_template", params: { template_id: modele.id }, headers: entete, as: :json
    assert_response :created
    assert_equal "Modèle verger (copie)", JSON.parse(response.body)["project"]["name"]
  end

  test "une formation ne se crée que par qui porte Academy, comme en v1" do
    entete = ORIGINE.merge("X-Hub-Id" => @hub.id.to_s)
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    assert_no_difference -> { Project.count } do
      post "/api/v1/projects", params: { name: "Session", kind: "academy" }, headers: entete, as: :json
    end
    assert_response :forbidden
    assert_equal "academy_from_academy", JSON.parse(response.body).dig("error", "code")

    InterfaceGrant.create!(user: @moi, hub: @hub, interface: "academio", granted_by: @moi)
    post "/api/v1/projects", params: { name: "Session", kind: "academy" }, headers: entete, as: :json
    assert_response :created
  end

  test "nouveau projet : sans session, 401" do
    sign_out
    get "/api/v1/my/projects/new"
    assert_response :unauthorized
  end
end
