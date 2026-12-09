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
  ORIGINE = "http://www.example.com".freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub, lui, écrit partout
    @projet, @todoset = projet("Verger", membre: true)
    @printemps = liste("Printemps")
    @ete = liste("Été")
    en_coulisse { @printemps.recordable.track_on_hill!(@todoset) }
    sign_in_as @moi
  end

  def en_coulisse(&) = Current.set(session: nil, user: @autre, &)

  def projet(nom, membre: false, hub: @hub, **attrs)
    en_coulisse do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: "invite_only", **attrs)
      p.project_memberships.create!(user: @moi) if membre
      p.project_memberships.create!(user: @autre)
      [ p, p.install_tool!(kind: "todoset", name: "Tâches", creator: @autre).root_recording ]
    end
  end

  def liste(titre, parent: @todoset, projet: @projet)
    en_coulisse { Recording.compose!(bucket: projet, creator: @autre, parent: parent, recordable: Todolist.new, title: titre) }
  end

  def lire(id = @projet.id)
    get "/api/v1/my/projects/#{id}/hill_chart"
    assert_response :success
    JSON.parse(response.body)["hill_chart"]
  end

  def ecrire(verbe, chemin, corps = {}, hub: @hub)
    send(verbe, chemin, params: corps.to_json,
                        headers: { "Content-Type" => "application/json", "Origin" => ORIGINE, "X-Hub-Id" => hub.id.to_s })
  end

  def chemin(suite) = "/api/v1/my/projects/#{@projet.id}/#{suite}"

  test "la colline : listes suivies ou non, positions, couleurs, instantanés du plus récent au plus ancien" do
    en_coulisse do
      HillChartSnapshot.record!(@todoset, actor: @autre, dragged: { @printemps.id.to_s => 10 }, note: "<p>Début</p>")
      HillChartSnapshot.record!(@todoset, actor: @autre, dragged: { @printemps.id.to_s => 55 })
    end
    colline = lire
    assert_equal @todoset.id, colline.dig("todoset", "id")
    assert_equal false, colline.dig("projet", "read_only")
    assert_equal [ "Printemps", "Été" ], colline["listes"].map { _1["title"] }
    assert_equal [ true, false ], colline["listes"].map { _1["suivie"] }
    assert_equal 55, colline["listes"].first["position"]
    assert_match(/\A#/, colline["listes"].first["couleur"])
    assert_equal [ 55, 10 ], colline["instantanes"].map { _1["points"].first["position"] }
    assert_equal "Début", Nokogiri::HTML5.fragment(colline["instantanes"].last["note_html"]).text.strip
    assert_equal @autre.display_name, colline["instantanes"].first.dig("auteur", "name")
    assert_includes colline["personnes"].map { _1["id"] }, @moi.id
  end

  test "un instantané garde fidèle une liste retirée du suivi depuis" do
    en_coulisse do
      HillChartSnapshot.record!(@todoset, actor: @autre, dragged: { @printemps.id.to_s => 40 })
      @printemps.recordable.untrack_on_hill!
    end
    colline = lire
    assert_equal [ false, false ], colline["listes"].map { _1["suivie"] }
    assert_equal [ "Printemps" ], colline["instantanes"].first["points"].map { _1["title"] }
  end

  test "enregistrer une mise à jour : positions bornées, note, instantané daté, abonnés prévenus" do
    @todoset.subscribe!(@autre)
    assert_difference -> { @todoset.children.where(recordable_type: "HillChartSnapshot").count }, 1 do
      ecrire :post, chemin("hill_chart/updates"), { positions: { @printemps.id => 130, @ete.id => 70 }, note: "<p>On avance</p>" }
    end
    assert_response :created
    assert_equal 100, @printemps.recordable.reload.hill_position
    assert_not @ete.recordable.reload.tracked_on_hill?, "une liste non suivie ne bouge pas"
    snap = JSON.parse(response.body).dig("hill_chart", "instantanes", 0)
    assert_equal @moi.display_name, snap.dig("auteur", "name")
    assert_equal [ 100 ], snap["points"].map { _1["position"] }
  end

  test "ne prévenir personne, ou des personnes précises du projet seulement" do
    etranger = User.create!(email_address: "etranger.exemple@exemple.org", password: "password")
    assert_no_difference -> { Notification.where(recipient: @autre, kind: "hill_chart").count } do
      ecrire :post, chemin("hill_chart/updates"), { positions: {}, notify: "none" }
    end
    assert_response :created
    assert_difference -> { Notification.where(recipient: @autre, kind: "hill_chart").count }, 1 do
      assert_no_difference -> { Notification.where(recipient: etranger, kind: "hill_chart").count } do
        ecrire :post, chemin("hill_chart/updates"), { positions: {}, notify: "selected", notify_user_ids: [ @autre.id, etranger.id ] }
      end
    end
    assert_response :created
  end

  test "suivre puis ne plus suivre une liste" do
    ecrire :post, chemin("hill_chart/lists/#{@ete.id}/tracking")
    assert_response :success
    assert @ete.recordable.reload.tracked_on_hill?
    assert_equal [ true, true ], JSON.parse(response.body).dig("hill_chart", "listes").map { _1["suivie"] }
    ecrire :delete, chemin("hill_chart/lists/#{@ete.id}/tracking")
    assert_response :success
    assert_not @ete.recordable.reload.tracked_on_hill?
  end

  test "suivre la liste d'un autre projet : introuvable" do
    ailleurs, todoset = projet("Autre", membre: true)
    l = liste("Là", parent: todoset, projet: ailleurs)
    ecrire :post, chemin("hill_chart/lists/#{l.id}/tracking")
    assert_response :not_found
    assert_not l.recordable.reload.tracked_on_hill?
  end

  test "un lecteur lit la colline mais n'écrit pas (403 read_only_project)" do
    lecture, todoset = projet("Pépinière")
    l = liste("Boutures", parent: todoset, projet: lecture)
    en_coulisse { l.recordable.track_on_hill!(todoset) }
    assert_equal true, lire(lecture.id).dig("projet", "read_only")

    ecrire :post, "/api/v1/my/projects/#{lecture.id}/hill_chart/updates", { positions: { l.id => 80 } }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
    assert_not_equal 80, l.recordable.reload.hill_position
    ecrire :delete, "/api/v1/my/projects/#{lecture.id}/hill_chart/lists/#{l.id}/tracking"
    assert_response :forbidden
    assert l.recordable.reload.tracked_on_hill?
  end

  test "un lecteur ne dépose pas de modèle (403 read_only_project)" do
    lecture, = projet("Pépinière")
    m = modele
    ecrire :post, "/api/v1/my/projects/#{lecture.id}/template_copies", { template_id: m.id }
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
  end

  test "un projet d'un hub dont je ne suis pas membre, ou sans outil Tâches : introuvable" do
    memberships(:one_catalunya).delete
    ailleurs, = projet("Ailleurs", hub: hubs(:catalunya), membre: true, access: "all_access")
    get "/api/v1/my/projects/#{ailleurs.id}/hill_chart"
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
    post network_impersonations_path, params: { user_id: @moi.id, hub_id: @hub.id }

    get chemin("hill_chart")
    assert_response :success
    ecrire :post, chemin("hill_chart/updates"), { positions: {} }
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    ecrire :post, chemin("hill_chart/lists/#{@ete.id}/tracking")
    assert_response :forbidden
    assert_not @ete.recordable.reload.tracked_on_hill?
  end

  # ── Utiliser un modèle de liste ─────────────────────────────────────────────

  def modele(nom = "Plantation", hub: @hub, lignes: "Commander les plants | J-7\nPlanter | J\nRanger le matériel")
    m = TodolistTemplate.create!(hub: hub, name: nom, creator: @autre)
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
    liste = Recording.find(JSON.parse(response.body).dig("liste", "id"))
    assert_equal @todoset.id, liste.parent_id
    assert_equal "Plantation", liste.title
    taches = liste.children.order(:position, :created_at)
    assert_equal [ "Commander les plants", "Planter", "Ranger le matériel" ], taches.map(&:title)
    assert_equal [ Date.new(2027, 3, 8), Date.new(2027, 3, 15), nil ], taches.map { _1.recordable.due_on }
  end

  test "une date d'ancrage illisible retombe sur aujourd'hui" do
    m = modele
    ecrire :post, chemin("template_copies"), { template_id: m.id, anchor: "pas une date" }
    assert_response :created
    liste = Recording.find(JSON.parse(response.body).dig("liste", "id"))
    assert_equal Date.current, liste.children.order(:position, :created_at).second.recordable.due_on
  end

  test "un modèle d'un autre hub : introuvable, rien n'est déposé" do
    autre = modele("Plantilla", hub: hubs(:catalunya))
    assert_no_difference -> { Recording.count } do
      ecrire :post, chemin("template_copies"), { template_id: autre.id }
    end
    assert_response :not_found
  end

  test "déposer un modèle en prise d'identité : refusé" do
    m = modele
    admin = User.create!(email_address: "admin.exemple@exemple.org", password: "password", superadmin: true)
    Membership.create!(user: admin, hub: @hub, role: "admin")
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @moi.id, hub_id: @hub.id }
    ecrire :post, chemin("template_copies"), { template_id: m.id }
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
  end

  # ── La page de discussion d'un instantané ──────────────────────────────────

  def instantane(note: nil, positions: { @printemps.id.to_s => 30 })
    en_coulisse { HillChartSnapshot.record!(@todoset, actor: @autre, dragged: positions, note: note, notify: "none") }
    @todoset.children.where(recordable_type: "HillChartSnapshot").order(:created_at).last
  end

  def lire_instantane(snap, projet_id: @projet.id)
    get "/api/v1/my/projects/#{projet_id}/hill_chart/snapshots/#{snap.id}"
  end

  test "un instantané : l'auteur, la note, les points, le fil de commentaires" do
    snap = instantane(note: "<p>On a défriché</p>")
    en_coulisse { Recording.compose!(bucket: @projet, creator: @autre, parent: snap, recordable: Comment.new(body: "<p>Bien joué</p>")) }
    lire_instantane(snap)
    assert_response :success
    page = JSON.parse(response.body)["project_hill_chart_snapshot"]
    assert_equal [ @projet.id, true ], [ page.dig("projet", "id"), page.dig("projet", "writable") ]
    assert_equal @todoset.id, page.dig("todoset", "id")
    assert_equal [ snap.id, @autre.display_name, 1 ], [ page.dig("instantane", "id"), page.dig("instantane", "auteur", "name"), page.dig("instantane", "commentaires") ]
    assert_includes page.dig("instantane", "note_html"), "On a défriché"
    assert_equal [ [ @printemps.id, "Printemps", 30 ] ], page.dig("instantane", "points").map { [ _1["liste_id"], _1["title"], _1["position"] ] }
    assert_equal [ "Bien joué" ], page["commentaires"].map { Nokogiri::HTML5.fragment(_1["body_html"]).text.strip }
    assert_equal false, page["commentaires_clos"]
  end

  test "un instantané d'un autre projet, d'un autre hub ou inconnu : 404" do
    snap = instantane
    autre_projet, = projet("Potager", membre: true)
    lire_instantane(snap, projet_id: autre_projet.id)
    assert_response :not_found
    lire_instantane(snap, projet_id: 0)
    assert_response :not_found
    get "/api/v1/my/projects/#{@projet.id}/hill_chart/snapshots/0"
    assert_response :not_found
    etranger, = projet("Plantilla", hub: hubs(:catalunya))
    lire_instantane(snap, projet_id: etranger.id)
    assert_response :not_found
  end
end
