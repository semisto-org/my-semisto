require "test_helper"
require_relative "../test_helpers/terranova_test_helper"

# « Ventiler sur »: an expense or a revenue goes on an Academy activity or on a
# design project, whose list is the one of Semisto Terranova. Fictional people
# and places, fake Terranova.
class ApiMyAdministrationAllocationTargetsTest < ActionDispatch::IntegrationTest
  TARGETS = "/api/v1/my/administration/allocation_targets".freeze
  EXPENSES = "/api/v1/my/administration/expenses".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    Terranova.transport = @terranova = FakeTerranova.new
    @terranova.answer "/api/hub/team", { team: { id: 3, name: "Semisto Wallonie", maps: 2 } }
    maps! [ 7, "Verger du Moulin" ], [ 8, "Les Trois Noyers" ], [ 9, "Clos Exemple" ]
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  teardown { Terranova.transport = nil }

  def maps!(*list) = @terranova.answer("/api/hub/rooms", { rooms: list.map { |id, name| { id: id, name: name, boundary: {} } } })
  def link! = TerranovaLink.connect!(hub: @hub, key: "thl_exemple", by: @user)
  def project(name, kind = "design", hub: @hub, **more) = Project.create!(hub: hub, name: name, kind: kind, creator: @user, **more)

  def groups
    get TARGETS
    assert_response :success
    response.parsed_body.dig("allocation_targets", "groups").to_h { |g| [ g["key"], g["options"] ] }
  end

  def labels(key) = groups.fetch(key).map { |o| o["label"] }

  def expense = @hub.expenses.create!(name: "Plants", amount_excl_vat_cents: 100_00, vat_rate: "0", status: "processing")

  test "without the administratio grant: 403" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get TARGETS
    assert_response :forbidden
    put "#{TARGETS}/7", params: { project_id: project("Verger").id }, headers: ORIGIN, as: :json
    assert_response :forbidden
  end

  test "Academy activities by date, the finished ones apart, and never an internal project or another hub's" do
    travel_to Date.new(2027, 1, 15) do
      project("Greffe", "academy", starts_on: "2027-04-02", ends_on: "2027-04-02")
      project("Mare", "academy", starts_on: "2027-03-13", ends_on: "2027-03-14")
      project("Taille d'hiver", "academy", starts_on: "2026-11-20", ends_on: "2026-11-20")
      project("Semis", "academy", starts_on: "2025-04-01", ends_on: "2025-04-02")
      project("Ancien cursus", "academy", starts_on: "2026-12-20", ends_on: "2026-12-20", status: "archived")
      project("Jetée", "academy", status: "trashed", trashed_at: Time.current)
      project("Conseil", "circle")
      project("Ailleurs", "academy", hub: hubs(:catalunya))

      found = groups
      names = found.transform_values { |options| options.map { |o| o["label"] } }
      assert_equal [ "Taille d'hiver", "Mare", "Greffe" ], names["academy"] & [ "Mare", "Greffe", "Taille d'hiver", "Semis", "Ancien cursus" ]
      assert_equal [ "Ancien cursus", "Semis" ], names["past_activities"] & [ "Mare", "Greffe", "Taille d'hiver", "Semis", "Ancien cursus" ]
      assert_empty names.values.flatten & [ "Conseil", "Ailleurs", "Jetée" ]
      assert_equal "13 mars 2027", found["academy"].find { |o| o["label"] == "Mare" }["detail"]
    end
  end

  test "design projects are Terranova's maps, each on the project it already has here" do
    link!
    named = project("Verger du Moulin (Jeanne et Paul)", status: "archived")
    pasted = project("Chantier des noyers")
    pasted.tools.create!(kind: "designer_map", url: "https://terranova.semisto.org/maps/8", name: "Carte")
    old = project("Jardin sans carte", status: "archived")

    design = groups["design"]
    assert_equal [ [ "map:9", "Clos Exemple" ], [ pasted.id.to_s, "Les Trois Noyers" ], [ named.id.to_s, "Verger du Moulin" ] ],
                 design.map { |o| o.values_at("key", "label") }
    assert_equal "Chantier des noyers", design.second["also"]
    former = labels("former_projects")
    assert_includes former, old.name
    assert_empty former & [ named.name, pasted.name ]
    assert_equal true, response.parsed_body.dig("allocation_targets", "from_terranova")
  end

  test "of two projects with the name of a map, the one that carries amounts is its accounts" do
    link!
    project("Clos Exemple (ancien)")
    used = project("Clos Exemple", status: "archived")
    expense.allocations.create!(project: used, amount_cents: 10_00)
    assert_equal used.id.to_s, groups["design"].find { |o| o["label"] == "Clos Exemple" }["key"]
  end

  test "without Terranova, the open design projects are offered" do
    project("Chantier ouvert")
    project("Chantier fini", status: "archived")
    assert_includes labels("design"), "Chantier ouvert"
    assert_includes labels("former_projects"), "Chantier fini"
    assert_equal false, response.parsed_body.dig("allocation_targets", "from_terranova")
  end

  test "Terranova down: the projects that have a map stay on offer, the others among the former ones" do
    link!
    project("Verger", terranova_map_id: 7, status: "archived")
    project("Chantier ouvert")
    @terranova.down = true
    assert_equal [ "Verger" ], labels("design")
    assert_includes labels("former_projects"), "Chantier ouvert"
  end

  test "an expense put on a map without a project here gives it one, once, out of the projects list" do
    link!
    record = expense
    assert_difference -> { @hub.projects.count }, 1 do
      patch "#{EXPENSES}/#{record.id}", params: { allocations_attributes: [ { project_id: "map:9", amount_euros: "60,00" } ] }, headers: ORIGIN, as: :json
      assert_response :success
    end
    made = record.reload.allocations.sole.project
    assert_equal [ "Clos Exemple", "design", 9, "archived", 60_00 ],
                 [ made.name, made.kind, made.terranova_map_id, made.status, record.allocations.sole.amount_cents ]

    assert_no_difference -> { Project.count } do
      patch "#{EXPENSES}/#{expense.id}/field", params: { field: "project_id", value: "map:9" }, headers: ORIGIN, as: :json
      assert_response :success
    end
    assert_equal 2, made.reload.expense_allocations.count
  end

  test "a refused piece leaves no project behind, and an unknown map is a 404" do
    link!
    record = expense
    assert_no_difference -> { Project.count } do
      patch "#{EXPENSES}/#{record.id}", params: { allocations_attributes: [ { project_id: "map:9", amount_euros: "150,00" } ] }, headers: ORIGIN, as: :json
      assert_response :unprocessable_entity
      patch "#{EXPENSES}/#{record.id}", params: { allocations_attributes: [ { project_id: "map:77", amount_euros: "10,00" } ] }, headers: ORIGIN, as: :json
      assert_response :not_found
    end
  end

  test "a revenue goes on a map too" do
    link!
    revenue = @hub.revenues.create!(name: "Offre", amount_excl_vat_cents: 100_00, vat_rate: "0", date: Date.current)
    patch "/api/v1/my/administration/revenues/#{revenue.id}", params: { allocations_attributes: [ { project_id: "map:8", amount_euros: "100,00" } ] }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 8, revenue.reload.allocations.sole.project.terranova_map_id
  end

  test "a map is put by hand on the project it is, design projects of this hub only" do
    link!
    wrong = project("Clos Exemple")
    right = project("Domaine au nom différent")
    wrong.update!(terranova_map_id: 9)
    put "#{TARGETS}/9", params: { project_id: right.id }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [ nil, 9 ], [ wrong.reload.terranova_map_id, right.reload.terranova_map_id ]

    [ project("Formation", "academy"), project("Ailleurs", hub: hubs(:catalunya)) ].each do |other|
      put "#{TARGETS}/9", params: { project_id: other.id }, headers: ORIGIN, as: :json
      assert_response :not_found
    end
  end
end
