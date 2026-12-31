require "test_helper"

# v2, l'onglet « Activité » d'un projet (GET /api/v1/my/projects/:id/activity).
# Ce que ce banc gèle :
# - le fil est celui de la v1 : les journées du plus récent au plus ancien,
#   le silence entre deux journées, une ligne par objet touché avec qui et quoi,
#   le lien vers la page React de l'élément (`LinkV2`), vers la v1 (/ouvrir) sinon ;
# - la pagination par curseur : la tranche suivante reprend où l'autre s'arrête,
#   sans doublon ni trou, et la journée coupée s'annonce comme une suite ;
# - un élément à la corbeille (ou sous un parent jeté) ne remonte pas ;
# - l'accès : projet sur invitation dont je ne suis pas, autre hub, corbeille,
#   gabarit, Builder : 404 ; un jeton sans `projecto` : 403 (avant la recherche) ;
#   sans session : 401 ;
# - le fil ne montre que ce projet-ci.
class ApiMyProjectActivityTest < ActionDispatch::IntegrationTest
  setup do
    # Midi, pour que « il y a une heure » tombe le même jour quelle que soit
    # l'heure du run (à 0 h 04 à Bruxelles, la veille).
    travel_to Time.zone.now.change(hour: 12)
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @me
  end

  def project(name, members: [ @me ], hub: @hub, creator: @other_one, tools: %w[message_board todoset vault], **attrs)
    Current.set(user: creator, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: creator, access: "invite_only", **attrs)
      ([ creator ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      tools.each { |k| p.install_tool!(kind: k, creator: creator) unless p.tools.exists?(kind: k) }
      p
    end
  end

  def root(project, type) = Recording.find_by!(bucket: project, recordable_type: type)

  # Un élément et SON événement, à la date voulue. Les événements que la
  # création a pu poser d'elle-même sont retirés : le banc décide du fil.
  def element(project, parent, recordable, title, il_y_a:, action: "created", actor: @other_one)
    Current.set(user: actor, hub: project.hub) do
      r = Recording.compose!(bucket: project, creator: actor, parent: parent, recordable: recordable, title: title)
      Event.where(target: r).delete_all
      event(r, il_y_a: il_y_a, action: action, actor: actor)
      r
    end
  end

  def event(recording, il_y_a:, action: "updated", actor: @other_one)
    Event.create!(bucket: recording.bucket, target: recording, actor: actor, action: action).tap do |e|
      e.update_columns(created_at: il_y_a.ago)
    end
  end

  def read(project, **params)
    get "/api/v1/my/projects/#{project.id}/activity", params: params
    assert_response :success
    JSON.parse(response.body)["project_activity"]
  end

  def clear(project) = Event.where(bucket: project).delete_all

  test "les journées du plus récent au plus ancien, avec le silence, qui et quoi par objet" do
    p = project("Verger des Sources", access: "all_access")
    clear(p)
    table = root(p, "MessageBoard")
    message = element(p, table, Message.new, "Plan de plantation", il_y_a: 1.hour)
    event(message, il_y_a: 50.minutes, action: "commented", actor: @me)
    list = element(p, root(p, "Todoset"), Todolist.new, "Chantier d'automne", il_y_a: 4.days)

    body = read(p)
    assert_equal "Verger des Sources", body.dig("project", "name")
    assert_equal({ "messages" => true, "tasks" => true, "documents" => true }, body["tabs"])
    days = body["days"]
    assert_equal [ Date.current.iso8601, 4.days.ago.to_date.iso8601 ], days.map { _1["date"] }
    assert_equal 0, days.first["silence"]
    assert_equal 3, days.second["silence"], "trois jours pleins sans rien entre les deux journées"
    assert_equal 2, days.first["active"]

    row = days.first["rows"].find { _1["recording_id"] == message.id }
    assert_equal "objet", row["kind"]
    assert_equal "Plan de plantation", row["title"]
    assert_equal({ "app" => "/projects/#{p.id}/messages/#{message.id}" }, row["link"])
    assert_includes row["actors"], @me.display_name
    assert_includes row["actors"], @other_one.display_name
    assert row["digest"].present?

    task = days.second["rows"].find { _1["recording_id"] == list.id }
    assert_equal({ "app" => "/projects/#{p.id}/todolists/#{list.id}" }, task["link"])
    assert_nil body["more_available"], "moins d'une tranche : pas de suite"
  end

  test "un geste sans objet (renommer le projet) se lit avec son acteur" do
    p = project("Verger")
    clear(p)
    Event.create!(bucket: p, target: p, actor: @other_one, action: "project_renamed")
    row = read(p)["days"].first["rows"].sole
    assert_equal "geste", row["kind"]
    assert_equal @other_one.display_name, row["actor"]
    assert_includes row["text"], "«\u00A0Verger\u00A0»", "des espaces insécables dans les guillemets"
    assert_not_includes row["text"], "« "
    assert_not_includes row["text"], "<span"
  end

  test "le fil ne montre que ce projet-ci" do
    p = project("Verger")
    neighbour = project("Voisin")
    clear(p)
    clear(neighbour)
    element(p, root(p, "MessageBoard"), Message.new, "Ici", il_y_a: 1.hour)
    element(neighbour, root(neighbour, "MessageBoard"), Message.new, "Ailleurs", il_y_a: 1.hour)
    titles = read(p)["days"].flat_map { _1["rows"] }.map { _1["title"] }
    assert_equal [ "Ici" ], titles
  end

  test "un élément à la corbeille, ou sous un parent jeté, ne remonte pas" do
    p = project("Verger")
    clear(p)
    table = root(p, "MessageBoard")
    element(p, table, Message.new, "Visible", il_y_a: 1.hour)
    element(p, table, Message.new, "Jeté", il_y_a: 2.hours).update_columns(status: "trashed")
    list = element(p, root(p, "Todoset"), Todolist.new, "Liste jetée", il_y_a: 3.hours)
    element(p, list, Todo.new, "Tâche orpheline", il_y_a: 4.hours)
    list.update_columns(status: "trashed")
    body = read(p)
    titles = body["days"].flat_map { _1["rows"] }.map { _1["title"] }
    assert_equal [ "Visible" ], titles
    assert_not_includes response.body, "Jeté"
    assert_not_includes response.body, "orpheline"
  end

  test "une journée dont tout est à la corbeille n'annonce personne d'actif" do
    p = project("Verger")
    clear(p)
    table = root(p, "MessageBoard")
    element(p, table, Message.new, "Visible", il_y_a: 1.hour)
    element(p, table, Message.new, "Jeté", il_y_a: 3.days).update_columns(status: "trashed")
    days = read(p)["days"]
    empty = days.find { _1["date"] == 3.days.ago.to_date.iso8601 }
    assert_empty empty["rows"]
    assert_equal 0, empty["active"]
    assert_empty empty["people"]
    assert_equal 1, days.first["active"]
  end

  test "un curseur répété ou illisible est ignoré, pas une erreur 500" do
    p = project("Verger")
    clear(p)
    element(p, root(p, "MessageBoard"), Message.new, "Visible", il_y_a: 1.hour)
    get "/api/v1/my/projects/#{p.id}/activity", params: { cursor_at: [ "x" ], cursor_id: [ "y" ], after_day: [ "z" ] }
    assert_response :success
    get "/api/v1/my/projects/#{p.id}/activity?cursor_at[]=x&cursor_id[]=1&after_day[]=2026-01-01"
    assert_response :success
    assert_equal [ "Visible" ], JSON.parse(response.body)["project_activity"]["days"].flat_map { _1["rows"] }.map { _1["title"] }
  end

  test "la tranche suivante reprend au curseur, sans doublon ni trou" do
    p = project("Verger")
    clear(p)
    table = root(p, "MessageBoard")
    limit = ActivityController::PAGE_LIMIT
    # Un message par tranche de cinq minutes : la frontière tombe dans une journée.
    all = (1..limit + 4).map { |i| element(p, table, Message.new, "Message #{i}", il_y_a: (i * 5).minutes) }

    first = read(p)
    rest = first["more_available"]
    assert rest, "une tranche pleine annonce une suite"
    assert_equal %w[after_day cursor_at cursor_id], rest.keys.sort

    second = read(p, **rest.symbolize_keys)
    assert_nil second["more_available"]
    ids = ->(body) { body["days"].flat_map { _1["rows"] }.filter_map { _1["recording_id"] } }
    a, b = ids.(first), ids.(second)
    assert_equal limit, a.size
    assert_empty a & b, "aucun doublon"
    assert_equal all.map(&:id).sort, (a + b).sort, "aucun trou"
    if second["days"].first["date"] == first["days"].last["date"]
      assert second["days"].first["more_available"], "la journée coupée s'annonce comme une suite"
      assert_nil second["days"].first["clocking"]
    end
  end

  test "projet sur invitation dont je ne suis pas : 404, comme le cadre v1" do
    closed = project("Standard fermé", members: [])
    get "/api/v1/my/projects/#{closed.id}/activity"
    assert_response :not_found
    assert_not_includes response.body, "Standard fermé"
  end

  test "projet tout le hub dont je ne suis pas membre : lisible" do
    open = project("Ouvert", members: [], access: "all_access")
    assert_equal "Ouvert", read(open).dig("project", "name")
  end

  test "projet d'un hub dont je ne suis pas membre : 404, même avec son X-Hub-Id" do
    elsewhere = hubs(:catalunya)
    elsewhere.memberships.find_or_create_by!(user: @other_one) { _1.role = "admin" }
    p = project("Secret", hub: elsewhere, members: [], access: "all_access")
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{p.id}/activity"
    assert_response :not_found
    get "/api/v1/my/projects/#{p.id}/activity", headers: { "X-Hub-Id" => elsewhere.id.to_s }
    assert_includes [ 404, 422 ], response.status
    assert_not_includes response.body, "Secret"
  end

  test "le projet se résout dans son hub, sans X-Hub-Id, s'il est l'un des miens" do
    elsewhere = hubs(:catalunya)
    assert @me.memberships.exists?(hub: elsewhere)
    p = project("Huerta", hub: elsewhere)
    assert_equal elsewhere.id, read(p).dig("project", "hub_id")
  end

  test "corbeille, gabarit : 404" do
    discarded = project("Jeté")
    discarded.update_columns(status: "trashed")
    template = project("Gabarit")
    template.update_columns(is_template: true)
    [ discarded, template ].each do |p|
      get "/api/v1/my/projects/#{p.id}/activity"
      assert_response :not_found, p.name
    end
  end

  test "un jeton sans projecto sur un id inexistant : 403, pas 404" do
    reset!
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/projects/0/activity", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "sans session : 401" do
    p = project("Verger")
    reset!
    get "/api/v1/my/projects/#{p.id}/activity"
    assert_response :unauthorized
  end
end
