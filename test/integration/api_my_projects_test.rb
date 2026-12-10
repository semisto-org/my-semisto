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

  # ── L'annuaire des projets (`projects#directory` en v1) : dossiers, types, badges ──────────────

  test "les dossiers et les types de l'annuaire : l'ordre posé à la main, le type de chaque projet, tous les types dans l'ordre de Project::KINDS" do
    second = @hub.folders.create!(name: "Second", icon: "🌳", position: 2)
    premier = @hub.folders.create!(name: "Premier", position: 1)
    vide = @hub.folders.create!(name: "Dossier vide")
    @verger.update!(folder: second)
    design = projet("Jardin", membre: true, kind: "design")
    corps = lire(vue: "tous")
    ordre = Folder.where(hub: @hub).ordered.pluck(:id)
    assert_operator ordre.index(premier.id), :<, ordre.index(second.id), "l'ordre posé à la main"
    assert_equal ordre, corps["dossiers"].select { _1["hub_id"] == @hub.id }.map { _1["id"] }, "l'ordre de Folder.ordered, tous les dossiers"
    assert_includes corps["dossiers"].map { _1["id"] }, vide.id
    assert_equal({ "id" => second.id, "hub_id" => @hub.id, "name" => "Second", "icon" => "🌳" }, corps["dossiers"].find { _1["id"] == second.id })
    assert_equal Project::KINDS, corps["types"].map { _1["key"] }
    assert_equal "Standard", corps["types"].find { _1["key"] == "circle" }["label"]
    lignes = corps["projets"].to_h { [ _1["name"], _1 ] }
    assert_equal second.id, lignes["Verger"]["folder_id"]
    assert_equal "design", lignes["Jardin"]["kind_key"]
    assert_nil lignes["Jardin"]["folder_id"]
    assert_not_nil design
  end

  test "le dossier d'un autre hub n'est jamais dans la liste" do
    ailleurs = hubs(:catalunya)
    ailleurs.folders.create!(name: "Dossier catalan")
    memberships(:one_catalunya).delete
    noms_dossiers = lire(vue: "tous")["dossiers"].map { _1["name"] }
    assert_not_includes noms_dossiers, "Dossier catalan"
  end

  test "un nom de dossier ne fuit pas : celui qui ne porte que des projets que je ne lis pas n'est pas envoyé, un dossier vide si" do
    session = @hub.folders.create!(name: "Dossier des sessions fermées")
    projet("Session fermée", kind: "academy", access: "invite_only").update!(folder: session)
    vide = @hub.folders.create!(name: "Dossier vide")
    mixte = @hub.folders.create!(name: "Dossier mixte")
    projet("Fermé mixte", access: "invite_only").update!(folder: mixte)
    projet("Ouvert mixte", access: "all_access").update!(folder: mixte)
    noms_dossiers = lire(vue: "tous")["dossiers"].map { _1["name"] }
    assert_not_includes noms_dossiers, "Dossier des sessions fermées"
    assert_includes noms_dossiers, vide.name
    assert_includes noms_dossiers, mixte.name

    memberships(:one_wallonie).update_column(:projects_access, "own")
    prive = @hub.folders.create!(name: "Dossier réservé")
    projet("Réservé aux autres", access: "invite_only").update!(folder: prive)
    noms_own = lire(vue: "tous")["dossiers"].map { _1["name"] }
    assert_not_includes noms_own, "Dossier réservé"
    assert_includes noms_own, vide.name
  end

  test "le badge de l'annuaire : ouvert à tous se lit sur le projet, le membre aussi, l'archivé aussi" do
    projet("Place du village", access: "all_access")
    projet("Réservé", access: "invite_only")
    projet("Rangé", membre: true).update!(status: "archived")
    lignes = lire(vue: "tous")["projets"].to_h { [ _1["name"], _1 ] }
    assert lignes["Place du village"]["ouvert"]
    assert_not lignes["Place du village"]["member"]
    assert_not lignes["Réservé"]["ouvert"]
    assert lignes["Réservé"]["read_only"]
    assert lignes["Verger"]["member"]
    assert lignes["Rangé"]["archived"]
  end

  # ── L'accueil de la v1 (`projects#index`) : QG, mis en avant, personnes actives, modèles ────────

  def accueil(params = {}) = lire(params)["accueil"]

  test "l'accueil : le QG du hub, même quand je n'en suis pas membre, jamais dans mes projets sans l'être" do
    hq = @hub.ensure_hq!(@autre)
    corps = lire
    assert_equal [ hq.id ], corps["accueil"]["qg"].map { _1["id"] }
    assert corps["accueil"]["qg"].first["hq"]
    assert_not_includes noms(corps), hq.name
  end

  test "l'accueil : les projets mis en avant que je vois, pas le QG, pas ceux sur invitation que je n'ai pas, pas les archivés" do
    visible = projet("Academy", access: "all_access", featured: true)
    projet("Secret", access: "invite_only", featured: true)
    projet("Ancien pôle", access: "all_access", featured: true).update!(status: "archived")
    projet("Ordinaire", access: "all_access")
    hq = @hub.ensure_hq!(@autre)
    hq.update_columns(featured: true)
    mis = accueil["mis_en_avant"]
    assert_equal [ visible.id ], mis.map { _1["id"] }
    assert mis.first["featured"]
    assert_not_includes mis.map { _1["id"] }, hq.id
  end

  test "l'accueil : les personnes actives des dernières 24 h, dans mes projets seulement, douze au plus avec le total vrai" do
    ouvert = projet("Place du village", access: "all_access")
    secret = projet("Secret", access: "invite_only")
    Event.create!(bucket: ouvert, actor: @autre, action: "updated", target: ouvert)
    Event.create!(bucket: secret, actor: @moi, action: "updated", target: secret)
    ancien = Event.create!(bucket: ouvert, actor: @moi, action: "updated", target: ouvert)
    ancien.update_columns(created_at: 2.days.ago)
    actifs = accueil["actifs"]
    assert_equal 1, actifs.size
    assert_equal @hub.id, actifs.first["hub_id"]
    assert_equal 1, actifs.first["total"]
    assert_equal [ @autre.id ], actifs.first["personnes"].map { _1["id"] }
  end

  test "l'accueil : récemment visités, du plus récent au plus ancien, sans étoilés, sans projet jamais ouvert ni sur invitation fermé" do
    premier = projet("Premier", membre: true, access: "all_access")
    second = projet("Second", membre: true, access: "all_access")
    etoile = projet("Étoilé", membre: true, access: "all_access")
    projet("Jamais ouvert", membre: true, access: "all_access")
    secret = projet("Secret", access: "invite_only")
    ProjectVisit.create!(user: @moi, project: premier, visited_at: 3.days.ago)
    ProjectVisit.create!(user: @moi, project: second, visited_at: 1.hour.ago)
    ProjectVisit.create!(user: @moi, project: etoile, visited_at: 1.minute.ago)
    ProjectVisit.create!(user: @moi, project: secret, visited_at: 1.minute.ago)
    ProjectMembership.etoiler!(project: etoile, user: @moi, starred: true)
    recents = accueil["recents"]
    assert_equal [ second.id, premier.id ], recents.map { _1["id"] }
    assert_equal({ "id" => second.id, "name" => "Second", "hub_id" => @hub.id }, recents.first)
  end

  test "l'accueil : rien de visité, pas de rangée" do
    projet("Neuf", membre: true, access: "all_access")
    assert_equal [], accueil["recents"]
  end

  test "l'accueil : personne n'a bougé, la liste est vide" do
    assert_equal [], accueil["actifs"]
  end

  test "l'accueil : les modèles actifs de mes hubs, jamais un modèle archivé ni d'un hub dont je ne suis pas" do
    modele = projet("Modèle verger", is_template: true)
    projet("Modèle archivé", is_template: true, status: "archived")
    ailleurs = hubs(:catalunya)
    catalan = Project.create!(hub: ailleurs, name: "Modèle catalan", kind: "circle", creator: @autre, is_template: true)
    modeles = accueil["modeles"]
    assert_includes modeles, { "id" => modele.id, "name" => "Modèle verger", "hub_id" => @hub.id }
    assert_includes modeles.map { _1["id"] }, catalan.id # je suis membre du hub catalan : il est le mien
    assert_not_includes modeles.map { _1["name"] }, "Modèle archivé"
    memberships(:one_catalunya).delete
    assert_not_includes accueil["modeles"].map { _1["id"] }, catalan.id
  end

  test "l'accueil : un projet que je ne peux pas ouvrir (invitation, hub étranger) n'y est jamais, et un gabarit n'est ni QG ni mis en avant" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    Current.set(user: @autre, hub: ailleurs) do
      Project.create!(hub: ailleurs, name: "Pôle étranger", kind: "circle", creator: @autre, access: "all_access", featured: true)
    end
    projet("Modèle en avant", is_template: true, featured: true)
    ids_noms = accueil["mis_en_avant"].map { _1["name"] }
    assert_not_includes ids_noms, "Pôle étranger"
    assert_not_includes ids_noms, "Modèle en avant"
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
