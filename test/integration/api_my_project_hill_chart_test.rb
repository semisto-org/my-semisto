require "test_helper"

# v2, le Hill Chart d'un projet (GET /api/v1/my/projects/:id/hill_chart) et ses
# gestes : « Enregistrer cette mise à jour » (POST …/updates), suivre / ne plus
# suivre une liste (…/lists/:id/tracking), puis « Utiliser un modèle de liste »
# (GET …/todolist_templates, POST …/template_copies). Ce que ce banc gèle :
# - la matière de l'écran v1 : listes suivies, positions, instantanés (du plus
#   récent au plus ancien) avec auteur, note, points ;
# - les écritures passent par les modèles de la v1 (`HillChartSnapshot.record!`,
#   `Todolist#track_on_hill!`, `TodolistTemplate#instantiate!`) ;
# - qui lit et qui écrit : membre, lecteur (403 read_only_project), autre hub et
#   sans session (404 / 401), prise d'identité (403 impersonation_refused).
class ApiMyProjectHillChartTest < ActionDispatch::IntegrationTest
  ORIGIN = "http://www.example.com".freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, écrit partout
    @projet, @todoset = projet("Verger", membre: true)
    @spring = liste("Printemps")
    @summer = liste("Été")
    backstage { @spring.recordable.track_on_hill!(@todoset) }
    sign_in_as @me
  end

  def backstage(&) = Current.set(session: nil, user: @other_one, &)

  def projet(name, membre: false, hub: @hub, **attrs)
    backstage do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: "invite_only", **attrs)
      p.project_memberships.create!(user: @me) if membre
      p.project_memberships.create!(user: @other_one)
      [ p, p.install_tool!(kind: "todoset", name: "Tâches", creator: @other_one).root_recording ]
    end
  end

  def liste(title, parent: @todoset, projet: @projet)
    backstage { Recording.compose!(bucket: projet, creator: @other_one, parent: parent, recordable: Todolist.new, title: title) }
  end

  def read(id = @projet.id)
    get "/api/v1/my/projects/#{id}/hill_chart"
    assert_response :success
    JSON.parse(response.body)["hill_chart"]
  end

  def ecrire(verb, path, body = {}, hub: @hub)
    send(verb, path, params: body.to_json,
                        headers: { "Content-Type" => "application/json", "Origin" => ORIGIN, "X-Hub-Id" => hub.id.to_s })
  end

  def chemin(rest) = "/api/v1/my/projects/#{@projet.id}/#{rest}"

  test "la colline : listes suivies ou non, positions, couleurs, instantanés du plus récent au plus ancien" do
    backstage do
      HillChartSnapshot.record!(@todoset, actor: @other_one, dragged: { @spring.id.to_s => 10 }, note: "<p>Début</p>")
      HillChartSnapshot.record!(@todoset, actor: @other_one, dragged: { @spring.id.to_s => 55 })
    end
    hill = read
    assert_equal @todoset.id, hill.dig("todoset", "id")
    assert_equal false, hill.dig("projet", "read_only")
    assert_equal [ "Printemps", "Été" ], hill["listes"].map { _1["title"] }
    assert_equal [ true, false ], hill["listes"].map { _1["suivie"] }
    assert_equal 55, hill["listes"].first["position"]
    assert_match(/\A#/, hill["listes"].first["couleur"])
    assert_equal [ 55, 10 ], hill["instantanes"].map { _1["points"].first["position"] }
    assert_equal "Début", Nokogiri::HTML5.fragment(hill["instantanes"].last["note_html"]).text.strip
    assert_equal @other_one.display_name, hill["instantanes"].first.dig("auteur", "name")
    assert_includes hill["personnes"].map { _1["id"] }, @me.id
  end

  test "un instantané garde fidèle une liste retirée du suivi depuis" do
    backstage do
      HillChartSnapshot.record!(@todoset, actor: @other_one, dragged: { @spring.id.to_s => 40 })
      @spring.recordable.untrack_on_hill!
    end
    hill = read
    assert_equal [ false, false ], hill["listes"].map { _1["suivie"] }
    assert_equal [ "Printemps" ], hill["instantanes"].first["points"].map { _1["title"] }
  end

  test "enregistrer une mise à jour : positions bornées, note, instantané daté, abonnés prévenus" do
    @todoset.subscribe!(@other_one)
    assert_difference -> { @todoset.children.where(recordable_type: "HillChartSnapshot").count }, 1 do
      ecrire :post, chemin("hill_chart/updates"), { positions: { @spring.id => 130, @summer.id => 70 }, note: "<p>On avance</p>" }
    end
    assert_response :created
    assert_equal 100, @spring.recordable.reload.hill_position
    assert_not @summer.recordable.reload.tracked_on_hill?, "une liste non suivie ne bouge pas"
    snap = JSON.parse(response.body).dig("hill_chart", "instantanes", 0)
    assert_equal @me.display_name, snap.dig("auteur", "name")
    assert_equal [ 100 ], snap["points"].map { _1["position"] }
  end

  test "ne prévenir personne, ou des personnes précises du projet seulement" do
    foreign = User.create!(email_address: "etranger.exemple@exemple.org", password: "password")
    assert_no_difference -> { Notification.where(recipient: @other_one, kind: "hill_chart").count } do
      ecrire :post, chemin("hill_chart/updates"), { positions: {}, notify: "none" }
    end
    assert_response :created
    assert_difference -> { Notification.where(recipient: @other_one, kind: "hill_chart").count }, 1 do
      assert_no_difference -> { Notification.where(recipient: foreign, kind: "hill_chart").count } do
        ecrire :post, chemin("hill_chart/updates"), { positions: {}, notify: "selected", notify_user_ids: [ @other_one.id, foreign.id ] }
      end
    end
    assert_response :created
  end

  test "suivre puis ne plus suivre une liste" do
    ecrire :post, chemin("hill_chart/lists/#{@summer.id}/tracking")
    assert_response :success
    assert @summer.recordable.reload.tracked_on_hill?
    assert_equal [ true, true ], JSON.parse(response.body).dig("hill_chart", "listes").map { _1["suivie"] }
    ecrire :delete, chemin("hill_chart/lists/#{@summer.id}/tracking")
    assert_response :success
    assert_not @summer.recordable.reload.tracked_on_hill?
  end

  test "suivre la liste d'un autre projet : introuvable" do
    elsewhere, todoset = projet("Autre", membre: true)
    l = liste("Là", parent: todoset, projet: elsewhere)
    ecrire :post, chemin("hill_chart/lists/#{l.id}/tracking")
    assert_response :not_found
    assert_not l.recordable.reload.tracked_on_hill?
  end

  test "un lecteur lit la colline mais n'écrit pas (403 read_only_project)" do
    reading, todoset = projet("Pépinière")
    l = liste("Boutures", parent: todoset, projet: reading)
    backstage { l.recordable.track_on_hill!(todoset) }
    assert_equal true, read(reading.id).dig("projet", "read_only")

    ecrire :post, "/api/v1/my/projects/#{reading.id}/hill_chart/updates", { positions: { l.id => 80 } }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    assert_not_equal 80, l.recordable.reload.hill_position
    ecrire :delete, "/api/v1/my/projects/#{reading.id}/hill_chart/lists/#{l.id}/tracking"
    assert_response :forbidden
    assert l.recordable.reload.tracked_on_hill?
  end

  test "un lecteur ne dépose pas de modèle (403 read_only_project)" do
    reading, = projet("Pépinière")
    m = modele
    ecrire :post, "/api/v1/my/projects/#{reading.id}/template_copies", { template_id: m.id }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
  end

  test "un projet d'un hub dont je ne suis pas membre, ou sans outil Tâches : introuvable" do
    memberships(:one_catalunya).delete
    elsewhere, = projet("Ailleurs", hub: hubs(:catalunya), membre: true, access: "all_access")
    get "/api/v1/my/projects/#{elsewhere.id}/hill_chart"
    assert_response :not_found

    @hub.disable_tool!("todoset")
    get chemin("hill_chart")
    assert_response :not_found
  end

  test "sans session : 401" do
    reset!
    get chemin("hill_chart")
    assert_response :unauthorized
  end

  test "en prise d'identité : la colline se lit, aucun geste" do
    admin = User.create!(email_address: "admin.exemple@exemple.org", password: "password", superadmin: true)
    Membership.create!(user: admin, hub: @hub, role: "admin")
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @me.id, hub_id: @hub.id }

    get chemin("hill_chart")
    assert_response :success
    ecrire :post, chemin("hill_chart/updates"), { positions: {} }
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    ecrire :post, chemin("hill_chart/lists/#{@summer.id}/tracking")
    assert_response :forbidden
    assert_not @summer.recordable.reload.tracked_on_hill?
  end

  # ── Utiliser un modèle de liste ─────────────────────────────────────────────

  def modele(name = "Plantation", hub: @hub, lignes: "Commander les plants | J-7\nPlanter | J\nRanger le matériel")
    m = TodolistTemplate.create!(hub: hub, name: name, creator: @other_one)
    m.replace_items_from_text!(lignes)
    m
  end

  test "les modèles du hub avec leurs premières tâches et leur décalage ; ceux d'un autre hub n'y sont pas" do
    modele
    modele("Plantilla", hub: hubs(:catalunya))
    get chemin("todolist_templates")
    assert_response :success
    json = JSON.parse(response.body)
    assert_equal [ "Plantation" ], json["todolist_templates"].map { _1["name"] }
    m = json["todolist_templates"].first
    assert_equal 3, m["tasks"]
    assert_equal [ "J-7", "J", nil ], m["items"].map { _1["offset"] }
    assert_equal @todoset.id, json.dig("todoset", "id")
    assert_equal false, json["read_only"]
    assert_equal false, json["can_manage"]
  end

  test "déposer un modèle : une liste, ses tâches dans l'ordre, les échéances calées sur la date d'ancrage" do
    m = modele
    assert_difference -> { @todoset.children.where(recordable_type: "Todolist").count }, 1 do
      ecrire :post, chemin("template_copies"), { template_id: m.id, anchor: "2027-03-15" }
    end
    assert_response :created
    list = Recording.find(JSON.parse(response.body).dig("liste", "id"))
    assert_equal @todoset.id, list.parent_id
    assert_equal "Plantation", list.title
    tasks = list.children.order(:position, :created_at)
    assert_equal [ "Commander les plants", "Planter", "Ranger le matériel" ], tasks.map(&:title)
    assert_equal [ Date.new(2027, 3, 8), Date.new(2027, 3, 15), nil ], tasks.map { _1.recordable.due_on }
  end

  test "une date d'ancrage illisible retombe sur aujourd'hui" do
    m = modele
    ecrire :post, chemin("template_copies"), { template_id: m.id, anchor: "pas une date" }
    assert_response :created
    list = Recording.find(JSON.parse(response.body).dig("liste", "id"))
    assert_equal Date.current, list.children.order(:position, :created_at).second.recordable.due_on
  end

  test "un modèle d'un autre hub : introuvable, rien n'est déposé" do
    other = modele("Plantilla", hub: hubs(:catalunya))
    assert_no_difference -> { Recording.count } do
      ecrire :post, chemin("template_copies"), { template_id: other.id }
    end
    assert_response :not_found
  end

  test "déposer un modèle en prise d'identité : refusé" do
    m = modele
    admin = User.create!(email_address: "admin.exemple@exemple.org", password: "password", superadmin: true)
    Membership.create!(user: admin, hub: @hub, role: "admin")
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @me.id, hub_id: @hub.id }
    ecrire :post, chemin("template_copies"), { template_id: m.id }
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
  end

  # ── La page de discussion d'un instantané ──────────────────────────────────

  def instantane(note: nil, positions: { @spring.id.to_s => 30 })
    backstage { HillChartSnapshot.record!(@todoset, actor: @other_one, dragged: positions, note: note, notify: "none") }
    @todoset.children.where(recordable_type: "HillChartSnapshot").order(:created_at).last
  end

  def read_snapshot(snap, projet_id: @projet.id)
    get "/api/v1/my/projects/#{projet_id}/hill_chart/snapshots/#{snap.id}"
  end

  test "un instantané : l'auteur, la note, les points, le fil de commentaires" do
    snap = instantane(note: "<p>On a défriché</p>")
    backstage { Recording.compose!(bucket: @projet, creator: @other_one, parent: snap, recordable: Comment.new(body: "<p>Bien joué</p>")) }
    read_snapshot(snap)
    assert_response :success
    page = JSON.parse(response.body)["project_hill_chart_snapshot"]
    assert_equal [ @projet.id, true ], [ page.dig("projet", "id"), page.dig("projet", "writable") ]
    assert_equal @todoset.id, page.dig("todoset", "id")
    assert_equal [ snap.id, @other_one.display_name, 1 ], [ page.dig("instantane", "id"), page.dig("instantane", "auteur", "name"), page.dig("instantane", "commentaires") ]
    assert_includes page.dig("instantane", "note_html"), "On a défriché"
    assert_equal [ [ @spring.id, "Printemps", 30 ] ], page.dig("instantane", "points").map { [ _1["liste_id"], _1["title"], _1["position"] ] }
    assert_equal [ "Bien joué" ], page["commentaires"].map { Nokogiri::HTML5.fragment(_1["body_html"]).text.strip }
  end

  test "un instantané d'un autre projet, d'un autre hub ou inconnu : 404" do
    snap = instantane
    other_project, = projet("Potager", membre: true)
    read_snapshot(snap, projet_id: other_project.id)
    assert_response :not_found
    read_snapshot(snap, projet_id: 0)
    assert_response :not_found
    get "/api/v1/my/projects/#{@projet.id}/hill_chart/snapshots/0"
    assert_response :not_found
    foreign, = projet("Plantilla", hub: hubs(:catalunya))
    read_snapshot(snap, projet_id: foreign.id)
    assert_response :not_found
  end
end
