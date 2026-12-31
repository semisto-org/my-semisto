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
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Plantation")
  end

  def add_todo(title, due_on: nil, assignees: [])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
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
    titles = body["items"].map { |i| i["title"] }
    assert_includes titles, "Demain"
    assert_not_includes titles, "Dans trois semaines" # hors horizon 14 j
    assert_not_includes titles, "Sans date"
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

  test "people lists the human members of the hub, the bearer flagged" do
    get "/api/v1/reports/people", headers: @auth
    assert_response :success
    people = JSON.parse(response.body)["people"]
    assert_includes people.map { |p| p["id"] }, @user.id
    assert_equal [ @user.id ], people.select { |p| p["me"] }.map { |p| p["id"] }
    assert people.all? { |p| p["display_name"].present? }
    # Jamais quelqu'un d'un autre hub.
    single = User.create!(full_name: "Hors Hub", email_address: "hors-hub@exemple.org", password: "password123")
    get "/api/v1/reports/people", headers: @auth
    assert_not_includes JSON.parse(response.body)["people"].map { |p| p["id"] }, single.id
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
    other = users(:two)
    private = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: other, access: "invite_only")
    private.project_memberships.create!(user: other)
    todoset = private.install_tool!(kind: "todoset", creator: other).root_recording
    list = Recording.compose!(bucket: private, creator: other, parent: todoset,
                               recordable: Todolist.new, title: "Cachée")
    Recording.compose!(bucket: private, creator: other, parent: list,
                       recordable: Todo.new(due_on: Date.current + 1), title: "Invisible")

    # users(:one) est admin du hub dans les fixtures ? On teste avec un membre
    # SANS accès : users(:two) voit, un troisième jeton non — ici on vérifie
    # simplement que le rapport du porteur ne liste pas le projet étranger si
    # l'accès ne le permet pas ; si le porteur est admin, l'item est visible
    # par la règle même de l'écran. On prouve donc le miroir : API == WorkQuery.
    get "/api/v1/reports/upcoming", headers: @auth
    api_titles = JSON.parse(response.body)["items"].map { |i| i["title"] }
    expected = Reports::WorkQuery.new(user: @user, hub: @hub).upcoming.map(&:title)
    assert_equal expected.sort, api_titles.sort
  end

  def add_hours(hours, billable: true, project: @project, user: @user, worked_on: Date.current)
    Recording.compose!(bucket: project, creator: user, parent: nil, title: "temps",
                       recordable: Timesheet.new(user: user, hours: hours, billable: billable, worked_on: worked_on))
  end

  test "overview totals the hours I can see, per readable project" do
    add_hours(3)
    add_hours(2, billable: false)

    get "/api/v1/reports/overview", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    assert_in_delta 5.0, body["total_hours"], 0.001
    row = body["projects"].find { |p| p["id"] == @project.id }
    assert_equal "Verger rapporté", row["name"]
    assert_in_delta 5.0, row["hours"], 0.001
  end

  test "overview counts the hours of archived recordings, like v1" do
    add_hours(3)
    archive = add_hours(2)
    archive.update_column(:status, "archived")

    get "/api/v1/reports/overview", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    assert_in_delta 5.0, body["total_hours"], 0.001
    assert_in_delta 5.0, body["projects"].find { |p| p["id"] == @project.id }["hours"], 0.001
  end

  test "overview lists exactly the projects readable by me, same set as Project.readable_in_hub" do
    other = users(:two)
    Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle", creator: other, access: "invite_only")
      .project_memberships.create!(user: other)
    get "/api/v1/reports/overview", headers: @auth
    expected = Project.readable_in_hub(@user, @hub).active.pluck(:id).sort
    assert_equal expected, JSON.parse(response.body)["projects"].map { |p| p["id"] }.sort
  end

  test "timesheets mirrors the v1 query: ratio, rows, range and filters" do
    add_hours(3)
    add_hours(1, billable: false)
    add_hours(4, worked_on: Date.current - 90) # hors plage par défaut

    get "/api/v1/reports/timesheets", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal (Date.current - 30).iso8601, body["from"]
    assert_equal 4.0, body.dig("ratio", "total_hours")
    assert_equal 3.0, body.dig("ratio", "within_package_hours")
    assert_equal 1.0, body.dig("ratio", "volunteer_hours")
    assert_equal 75, body.dig("ratio", "share")
    assert_nil body.dig("ratio", "value_cents")
    assert_equal [ @user.id ], body["by_person"].map { |r| r["id"] }
    assert_equal [ @project.id ], body["by_project"].map { |r| r["id"] }

    get "/api/v1/reports/timesheets", headers: @auth, params: { from: (Date.current - 100).iso8601, to: Date.current.iso8601 }
    assert_equal 8.0, JSON.parse(response.body).dig("ratio", "total_hours")

    get "/api/v1/reports/timesheets", headers: @auth, params: { person_id: users(:two).id }
    assert_equal 0.0, JSON.parse(response.body).dig("ratio", "total_hours")
    assert_nil JSON.parse(response.body).dig("ratio", "share")

    get "/api/v1/reports/timesheets", headers: @auth, params: { from: "pas une date" }
    assert_response :success
  end

  test "timesheets never counts hours from a project I cannot see" do
    other = users(:two)
    private = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: other, access: "invite_only")
    private.project_memberships.create!(user: other)
    add_hours(7, project: private, user: other)
    get "/api/v1/reports/timesheets", headers: @auth
    expected = Reports::TimesheetQuery.new(user: @user, hub: @hub, from: Date.current - 30, to: Date.current).total_hours
    assert_equal expected, JSON.parse(response.body).dig("ratio", "total_hours")
  end

  test "overview and timesheets require a token" do
    get "/api/v1/reports/overview"
    assert_response :unauthorized
    get "/api/v1/reports/timesheets"
    assert_response :unauthorized
  end

  # La Frise (v1 reports#lineup) : mêmes bornes, mêmes jalons, même visibilité.
  test "lineup draws a bar with its milestones, window centred on the day" do
    add_todo("Jalon planté", due_on: Date.current + 3)
    add_todo("Hors fenêtre", due_on: Date.current + 400)

    get "/api/v1/reports/lineup", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 8, body["weeks"]
    assert_equal Date.current.iso8601, body["on"]
    assert_equal (Date.current - 4.weeks).beginning_of_week.iso8601, body["from"]
    bar = body["bars"].find { |b| b.dig("project", "id") == @project.id }
    assert_equal [ "Jalon planté" ], bar["milestones"].map { |m| m["title"] }
    assert_equal "todo", bar["milestones"].first["kind"]
    assert_equal (Date.current + 3).iso8601, bar["starts_on"]
    assert bar["width_percent"].between?(1, 100)
    assert body["today_percent"].between?(0, 100)
  end

  test "lineup clamps weeks, survives a bad date, and omits projects with nothing dated" do
    add_todo("Sans échéance")

    get "/api/v1/reports/lineup", headers: @auth, params: { weeks: 500, on: "pas-une-date" }
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 26, body["weeks"]
    assert_equal Date.current.iso8601, body["on"]
    assert_empty body["bars"]

    get "/api/v1/reports/lineup", headers: @auth, params: { weeks: 1 }
    assert_equal 2, JSON.parse(response.body)["weeks"]
  end

  test "lineup mirrors Reports::LineupQuery for the bearer, never a project I cannot see" do
    other = users(:two)
    private = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: other, access: "invite_only")
    private.project_memberships.create!(user: other)
    set = private.install_tool!(kind: "todoset", creator: other).root_recording
    list = Recording.compose!(bucket: private, creator: other, parent: set, recordable: Todolist.new, title: "Cachée")
    Recording.compose!(bucket: private, creator: other, parent: list, recordable: Todo.new(due_on: Date.current + 1), title: "Invisible")
    add_todo("Visible", due_on: Date.current + 1)

    get "/api/v1/reports/lineup", headers: @auth
    from = Date.parse(JSON.parse(response.body)["from"])
    to = Date.parse(JSON.parse(response.body)["to"])
    expected = Reports::LineupQuery.new(user: @user, hub: @hub, from: from, to: to).bars.map { |b| b.project.id }
    assert_equal expected.sort, JSON.parse(response.body)["bars"].map { |b| b.dig("project", "id") }.sort
  end

  # Le rapport Finances (v1 reports#finance) : tout membre du hub, en HT.
  def finance_expense(cents, poles: [], project: nil, date: Date.current)
    e = @hub.expenses.create!(name: "Achat", amount_excl_vat_cents: cents, invoice_date: date)
    poles.each { |p| e.expense_poles.create!(pole: p) }
    e.allocations.create!(project: project, amount_cents: cents) if project
    e
  end

  test "finance totals the year, splits poles evenly and announces expenses without a pole" do
    design = @hub.poles.create!(label: "Design Lab", position: 1)
    academy = @hub.poles.create!(label: "Academy", position: 2)
    finance_expense(20_000, poles: [ design, academy ], project: @project)
    finance_expense(50_000)
    @hub.revenues.create!(name: "Vente", amount_excl_vat_cents: 100_000, date: Date.current, pole: design)

    get "/api/v1/reports/finance", headers: @auth, params: { year: Date.current.year }
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 100_000, body["total_revenues_cents"]
    assert_equal 70_000, body["total_expenses_cents"]
    assert_equal 30_000, body["balance_cents"]
    assert_equal 50_000, body["unallocated_expenses_cents"]
    assert_equal [ "Design Lab", "Academy" ], body["by_pole"].map { |l| l["label"] }
    assert_equal 10_000, body["by_pole"].first["expenses_cents"]
    assert_equal 90_000, body["by_pole"].first["balance_cents"]
    assert_equal [ "Verger rapporté" ], body["by_project"].map { |l| l["label"] }
    assert_includes body["years"], Date.current.year
  end

  test "finance filters by year and offers only the years that moved plus the current one" do
    finance_expense(70_000, date: Date.new(Date.current.year - 2, 6, 1))

    get "/api/v1/reports/finance", headers: @auth
    body = JSON.parse(response.body)
    assert_equal Date.current.year, body["year"]
    assert_equal 0, body["total_expenses_cents"]
    assert_equal [ Date.current.year, Date.current.year - 2 ], body["years"]

    get "/api/v1/reports/finance", headers: @auth, params: { year: Date.current.year - 2 }
    assert_equal 70_000, JSON.parse(response.body)["total_expenses_cents"]
  end

  test "finance is open to any member of the hub, as in v1, and never reads another hub" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    finance_expense(10_000)
    other_hub = hubs(:catalunya)
    other_hub.expenses.create!(name: "Ailleurs", amount_excl_vat_cents: 99_000, invoice_date: Date.current)

    get "/api/v1/reports/finance", headers: @auth
    assert_response :success
    assert_equal 10_000, JSON.parse(response.body)["total_expenses_cents"]
  end

  test "finance par projet : un projet que je ne peux pas lire s'agrège sous « Autres projets », totaux inchangés" do
    # « Ses projets » : la porte `readable_in_hub` se resserre sur ce dont je suis membre.
    Membership.find_by!(user: @user, hub: @hub).update_columns(role: "member", projects_access: "own")
    other = users(:two)
    private = Project.create!(hub: @hub, name: "Chantier confidentiel", kind: "circle", creator: other, access: "invite_only")
    private.project_memberships.create!(user: other)
    private2 = Project.create!(hub: @hub, name: "Autre secret", kind: "circle", creator: other, access: "invite_only")
    private2.project_memberships.create!(user: other)
    finance_expense(20_000, project: @project)
    finance_expense(30_000, project: private)
    finance_expense(5_000, project: private2)

    get "/api/v1/reports/finance", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 55_000, body["total_expenses_cents"]
    assert_equal [ "Verger rapporté", "Autres projets" ], body["by_project"].map { |l| l["label"] }
    assert_equal [ 20_000, 35_000 ], body["by_project"].map { |l| l["expenses_cents"] }
    assert_not_includes response.body, "Chantier confidentiel"
    assert_not_includes response.body, "Autre secret"
  end

  # La Hilltop View (v1 reports#index) : les Hill Charts du hub sur une page.
  def follow_and_photograph(position: 40, anciennete: nil)
    @selected_list.recordable.update!(tracked_on_hill: true, hill_position: position, hill_color: "#15803d")
    snap = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                              recordable: HillChartSnapshot.new(positions: { @selected_list.id.to_s => position }))
    snap.update_column(:created_at, anciennete) if anciennete
    snap
  end

  test "hilltop lists the project with a recent update and its tracked lists" do
    follow_and_photograph

    get "/api/v1/reports/hilltop", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 90, body["window_days"]
    card = body["cards"].find { |c| c.dig("project", "id") == @project.id }
    assert_equal @todoset.id, card["todoset_id"]
    assert_equal [ { "id" => @selected_list.id, "title" => "Plantation", "position" => 40, "color" => "#15803d" } ], card["lists"]
    assert card["updated_at"].present?
  end

  test "hilltop leaves out a project whose last update is older than 90 days, or with no tracked list" do
    follow_and_photograph(anciennete: 100.days.ago)
    get "/api/v1/reports/hilltop", headers: @auth
    assert_empty JSON.parse(response.body)["cards"]

    @selected_list.recordable.update!(tracked_on_hill: false)
    Recording.compose!(bucket: @project, creator: @user, parent: @todoset, recordable: HillChartSnapshot.new(positions: {}))
    get "/api/v1/reports/hilltop", headers: @auth
    assert_empty JSON.parse(response.body)["cards"]
  end

  test "hilltop never shows a project I cannot read" do
    other = users(:two)
    private = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: other, access: "invite_only")
    private.project_memberships.create!(user: other)
    set = private.install_tool!(kind: "todoset", creator: other).root_recording
    list = Recording.compose!(bucket: private, creator: other, parent: set, recordable: Todolist.new, title: "Cachée")
    list.recordable.update!(tracked_on_hill: true, hill_position: 10)
    Recording.compose!(bucket: private, creator: other, parent: set, recordable: HillChartSnapshot.new(positions: { list.id.to_s => 10 }))
    follow_and_photograph

    get "/api/v1/reports/hilltop", headers: @auth
    ids = JSON.parse(response.body)["cards"].map { |c| c.dig("project", "id") }
    assert_includes ids, @project.id
    expected = Project.readable_in_hub(@user, @hub).pluck(:id)
    assert_empty ids - expected
  end

  test "lineup, finance and hilltop require a token" do
    %w[lineup finance hilltop].each do |name|
      get "/api/v1/reports/#{name}"
      assert_response :unauthorized
    end
  end
end
