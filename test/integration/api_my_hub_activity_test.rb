require "test_helper"

# v2, le fil d'activité du hub (GET /api/v1/my/hub/activity), v1 `activity#feed`.
# Ce que ce banc gèle :
# - le fil traverse les projets du hub, rangés par projet dans chaque journée ;
# - les filtres projet, personne et texte, ceux de l'écran v1 ;
# - l'accès : un projet sur invitation dont je ne suis pas ne s'y lit jamais
#   (ni ses lignes, ni son nom dans les choix du filtre) ; un autre hub non plus ;
# - la pagination par curseur, sans doublon ni trou, filtres repassés ;
# - un élément à la corbeille ne remonte pas ;
# - un jeton sans `projecto` : 403 ; sans session : 401.
class ApiMyHubActivityTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.now.change(hour: 12)
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def project(name, members: [ @me ], hub: @hub, creator: @other_one, access: "invite_only")
    Current.set(user: creator, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: creator, access: access)
      ([ creator ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: creator)
      Event.where(bucket: p).delete_all
      p
    end
  end

  def poster(project, title, il_y_a:, actor: @other_one)
    Current.set(user: actor, hub: project.hub) do
      root = Recording.find_by!(bucket: project, recordable_type: "MessageBoard")
      r = Recording.compose!(bucket: project, creator: actor, parent: root, recordable: Message.new, title: title)
      Event.where(target: r).delete_all
      Event.create!(bucket: project, target: r, actor: actor, action: "created").update_columns(created_at: il_y_a.ago)
      r
    end
  end

  def read(**params)
    get "/api/v1/my/hub/activity", params: params
    assert_response :success
    JSON.parse(response.body)["hub_activity"]
  end

  def titles_of(body) = body["days"].flat_map { _1["projects"] }.flat_map { _1["rows"] }.filter_map { _1["title"] }

  test "le fil traverse les projets, rangés par projet dans la journée, avec le silence" do
    a = project("Verger des Sources")
    b = project("Haie vive")
    poster(a, "Plan de plantation", il_y_a: 1.hour)
    poster(b, "Choix des essences", il_y_a: 2.hours)
    poster(a, "Vieux message", il_y_a: 4.days)

    body = read
    days = body["days"]
    assert_equal [ Date.current.iso8601, 4.days.ago.to_date.iso8601 ], days.map { _1["date"] }
    assert_equal 3, days.second["silence"]
    assert_equal [ "Haie vive", "Verger des Sources" ], days.first["projects"].map { _1["name"] }.sort
    row = days.first["projects"].find { _1["id"] == a.id }["rows"].sole
    assert_equal "Plan de plantation", row["title"]
    assert_equal({ "app" => "/projects/#{a.id}/messages/#{row["recording_id"]}" }, row["link"])
    assert_nil body["more_available"]
    assert_equal({ "project_id" => nil, "person_id" => nil, "q" => "" }, body["filters"])
  end

  test "les choix des filtres : les projets que je peux lire, les membres du hub" do
    open = project("Ouvert", members: [], access: "all_access")
    mine = project("Mien")
    closed = project("Standard fermé", members: [])
    body = read
    assert_includes body["projects"].map { _1["id"] }, open.id
    assert_includes body["projects"].map { _1["id"] }, mine.id
    assert_not_includes body["projects"].map { _1["id"] }, closed.id
    assert_not_includes response.body, "Standard fermé"
    assert_includes body["people"].map { _1["id"] }, @other_one.id
  end

  test "filtre par projet, par personne et par texte" do
    a = project("Verger des Sources")
    b = project("Haie vive")
    poster(a, "Plan de plantation", il_y_a: 1.hour, actor: @other_one)
    poster(b, "Choix des essences", il_y_a: 2.hours, actor: @me)

    assert_equal [ "Plan de plantation" ], titles_of(read(project_id: a.id))
    assert_equal [ a.id ], read(project_id: a.id)["filters"].values_at("project_id")
    assert_equal [ "Choix des essences" ], titles_of(read(person_id: @me.id))
    assert_equal [ "Choix des essences" ], titles_of(read(q: "essences"))
    assert_equal [ "Plan de plantation" ], titles_of(read(q: "verger")), "le nom du projet se cherche aussi"
    assert_equal [ "Choix des essences" ], titles_of(read(project_id: b.id, person_id: @me.id))
    assert_empty titles_of(read(project_id: a.id, person_id: @me.id))
  end

  test "une personne d'un autre hub est ignorée, pas honorée" do
    a = project("Verger")
    poster(a, "Ici", il_y_a: 1.hour)
    foreign = User.create!(full_name: "Camille Etrangere", email_address: "camille.etrangere@exemple.org", password: "secret-123456")
    body = read(person_id: foreign.id)
    assert_nil body["filters"]["person_id"]
    assert_equal [ "Ici" ], titles_of(body)
  end

  test "un projet sur invitation dont je ne suis pas ne se lit jamais, même filtré dessus" do
    closed = project("Standard fermé", members: [])
    poster(closed, "Secret de famille", il_y_a: 1.hour)
    poster(project("Ouvert", access: "all_access"), "Public", il_y_a: 2.hours)
    assert_equal [ "Public" ], titles_of(read)
    assert_empty titles_of(read(project_id: closed.id))
    assert_not_includes response.body, "Secret de famille"
    assert_empty titles_of(read(q: "Secret"))
  end

  test "un projet d'un autre hub ne s'y lit pas" do
    elsewhere = hubs(:catalunya)
    p = project("Huerta", hub: elsewhere)
    poster(p, "Autre hub", il_y_a: 1.hour)
    assert_not_includes titles_of(read), "Autre hub"
    assert_not_includes titles_of(read(project_id: p.id)), "Autre hub"
  end

  test "un élément à la corbeille ne remonte pas" do
    p = project("Verger")
    poster(p, "Visible", il_y_a: 1.hour)
    poster(p, "Jeté", il_y_a: 2.hours).update_columns(status: "trashed")
    assert_equal [ "Visible" ], titles_of(read)
    assert_not_includes response.body, "Jeté"
  end

  test "la tranche suivante reprend au curseur, sans doublon ni trou, filtres repassés" do
    p = project("Verger")
    limit = ActivityController::PAGE_LIMIT
    all = (1..limit + 4).map { |i| poster(p, "Message #{i}", il_y_a: (i * 5).minutes) }

    first = read(project_id: p.id)
    rest = first["more_available"]
    assert rest
    assert_equal %w[after_day cursor_at cursor_id], rest.keys.sort
    second = read(project_id: p.id, **rest.symbolize_keys)
    assert_nil second["more_available"]
    ids = ->(body) { body["days"].flat_map { _1["projects"] }.flat_map { _1["rows"] }.filter_map { _1["recording_id"] } }
    a, b = ids.(first), ids.(second)
    assert_equal limit, a.size
    assert_empty a & b
    assert_equal all.map(&:id).sort, (a + b).sort
  end

  test "un curseur illisible est ignoré, pas une erreur 500" do
    poster(project("Verger"), "Visible", il_y_a: 1.hour)
    get "/api/v1/my/hub/activity", params: { cursor_at: [ "x" ], cursor_id: [ "y" ], after_day: [ "z" ] }
    assert_response :success
  end

  test "un filtre non scalaire (project_id[]=1) est ignoré, pas une erreur 500" do
    a = project("Verger")
    poster(a, "Ici", il_y_a: 1.hour)
    get "/api/v1/my/hub/activity", params: { project_id: [ a.id ], person_id: { "x" => "1" } }
    assert_response :success
    body = JSON.parse(response.body)["hub_activity"]
    assert_nil body["filters"]["project_id"]
    assert_nil body["filters"]["person_id"]
    assert_equal [ "Ici" ], titles_of(body)
  end

  test "chaque projet du jour dit s'il est étoilé par moi" do
    a = project("Verger des Sources")
    b = project("Haie vive")
    poster(a, "Plan", il_y_a: 1.hour)
    poster(b, "Choix", il_y_a: 2.hours)
    a.project_memberships.find_by!(user: @me).update!(starred: true)
    groups = read["days"].first["projects"]
    assert_equal true, groups.find { _1["id"] == a.id }["starred"]
    assert_equal false, groups.find { _1["id"] == b.id }["starred"]
  end

  test "un jeton sans projecto : 403" do
    reset!
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/hub/activity", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "sans session : 401" do
    reset!
    get "/api/v1/my/hub/activity"
    assert_response :unauthorized
  end
end
