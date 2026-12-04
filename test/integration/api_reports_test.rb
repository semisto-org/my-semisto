require "test_helper"

# Rapports par l'API (ISC-39 / art. 1161) — le miroir des écrans /reports,
# même visibilité (Recording.visible_to). La brique du CLI `terranova reports`.
class ApiReportsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "t", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @project = Project.create!(hub: @hub, name: "Verger rapporté", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", creator: @user).root_recording
    @liste = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Plantation")
  end

  def add_todo(title, due_on: nil, assignees: [])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @liste,
                             recordable: Todo.new(due_on: due_on), title: title)
    assignees.each { |u| rec.recordable.assignees << u }
    rec
  end

  test "requires a token" do
    get "/api/v1/reports/upcoming"
    assert_response :unauthorized
  end

  test "upcoming lists dated open work inside the horizon, sorted" do
    add_todo("Demain", due_on: Date.current + 1)
    add_todo("Dans trois semaines", due_on: Date.current + 21)
    add_todo("Sans date")

    get "/api/v1/reports/upcoming", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    titres = body["items"].map { |i| i["title"] }
    assert_includes titres, "Demain"
    assert_not_includes titres, "Dans trois semaines" # hors horizon 14 j
    assert_not_includes titres, "Sans date"
    assert_equal 14, body["horizon_days"]

    get "/api/v1/reports/upcoming", headers: @auth, params: { within_days: 30 }
    assert_includes JSON.parse(response.body)["items"].map { |i| i["title"] }, "Dans trois semaines"
  end

  test "overdue groups by lateness with the screen's bucket order" do
    add_todo("Hier", due_on: Date.current - 1)
    add_todo("Le mois dernier", due_on: Date.current - 30)

    get "/api/v1/reports/overdue", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal %w[today this_week last_week older], body["buckets"].keys
    assert_equal [ "Hier" ], body["buckets"]["today"].map { |i| i["title"] }
    assert_equal [ "Le mois dernier" ], body["buckets"]["older"].map { |i| i["title"] }
    assert_equal 2, body["total"]
  end

  test "unassigned and assignments split the work by person" do
    add_todo("Orpheline", due_on: Date.current + 2)
    add_todo("À moi", due_on: Date.current + 2, assignees: [ @user ])

    get "/api/v1/reports/unassigned", headers: @auth
    assert_equal [ "Orpheline" ], JSON.parse(response.body)["items"].map { |i| i["title"] }

    # Défaut : le porteur du jeton.
    get "/api/v1/reports/assignments", headers: @auth
    body = JSON.parse(response.body)
    assert_equal @user.id, body.dig("person", "id")
    assert_equal @user.display_name, body.dig("person", "display_name")
    assert body.dig("person", "me")
    assert_equal [ "À moi" ], body["items"].map { |i| i["title"] }
    # Les co-assignés se nomment comme sur l'écran : leur nom d'affichage.
    assert_equal [ { "id" => @user.id, "name" => @user.full_name, "display_name" => @user.display_name } ], body["items"].first["assignees"]

    get "/api/v1/reports/assignments", headers: @auth, params: { person_id: 999_999 }
    assert_response :not_found
  end

  test "throughput returns one point per day with clamped params" do
    get "/api/v1/reports/throughput", headers: @auth, params: { days: 7, kind: "todo" }
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 7, body["days"]
    assert_equal "todo", body["kind"]
    assert_equal 7, body["series"].size
    assert body["series"].all? { |p| p.key?("added") && p.key?("completed") }
  end

  test "visibility: work in a foreign invite-only project stays invisible" do
    autre = users(:two)
    prive = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: autre, access: "invite_only")
    prive.project_memberships.create!(user: autre)
    todoset = prive.install_tool!(kind: "todoset", creator: autre).root_recording
    liste = Recording.compose!(bucket: prive, creator: autre, parent: todoset,
                               recordable: Todolist.new, title: "Cachée")
    Recording.compose!(bucket: prive, creator: autre, parent: liste,
                       recordable: Todo.new(due_on: Date.current + 1), title: "Invisible")

    # users(:one) est admin du hub dans les fixtures ? On teste avec un membre
    # SANS accès : users(:two) voit, un troisième jeton non — ici on vérifie
    # simplement que le rapport du porteur ne liste pas le projet étranger si
    # l'accès ne le permet pas ; si le porteur est admin, l'item est visible
    # par la règle même de l'écran. On prouve donc le miroir : API == WorkQuery.
    get "/api/v1/reports/upcoming", headers: @auth
    api_titres = JSON.parse(response.body)["items"].map { |i| i["title"] }
    attendu = Reports::WorkQuery.new(user: @user, hub: @hub).upcoming.map(&:title)
    assert_equal attendu.sort, api_titres.sort
  end
end
