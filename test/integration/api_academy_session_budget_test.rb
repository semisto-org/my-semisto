require "test_helper"

# v2: the « Budget » tab (`GET /api/v1/my/academy/sessions/:id/budget`), its
# planned costs (`/projects/:id/budget_lines`) and the question asked in
# Administratif (`GET /my/administration/budget_lines`).
class ApiAcademySessionBudgetTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @member = users(:two) # plain member, no grant
    @session = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", creator: @admin, access: "invite_only", vat_rate: 21, max_participants: 12)
    [ @admin, @member ].each { |u| @session.project_memberships.create!(user: u) }
    @list = @session.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
  end

  def connect!(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def body = JSON.parse(response.body)

  def read_budget
    get "/api/v1/my/academy/sessions/#{@list.id}/budget"
    assert_response :success
    body["academy_session_budget"]
  end

  def add(**params) = post("/api/v1/projects/#{@session.id}/budget_lines", headers: ORIGIN, as: :json, params: { label: "Plants", per: "session", quantity: "1", unit_euros: "150" }.merge(params))

  test "a member of the session plans a cost, corrects it, removes it" do
    connect!(@member)
    b = read_budget
    assert_equal [ true, false, [] ], [ b["writable"], b["search_suppliers"], b["scenarios"].last["rows"] ]
    assert_equal "/app/academy/sessions/#{@list.id}/budget", b.dig("entete", "onglets").find { |o| o["cle"] == "budget" }["url"]

    add(supplier: "Pépinière Exemple", due_on: "2027-03-01")
    assert_response :created
    id = body.dig("budget_line", "id")
    row = read_budget["scenarios"].last["rows"].sole
    assert_equal [ "Plants", 15_000, "upcoming", "2027-03-01" ], row.values_at("label", "planned_cents", "state", "due_on")
    assert_equal "Pépinière Exemple", row.dig("line", "supplier")

    patch "/api/v1/projects/#{@session.id}/budget_lines/#{id}", headers: ORIGIN, params: { unit_euros: "162,50" }, as: :json
    assert_response :success
    assert_equal [ 16_250, "Pépinière Exemple" ], body["budget_line"].values_at("unit_cents", "supplier")

    delete "/api/v1/projects/#{@session.id}/budget_lines/#{id}", headers: ORIGIN
    assert_response :no_content
    assert_empty read_budget["scenarios"].last["rows"]
    delete "/api/v1/projects/#{@session.id}/budget_lines/#{id}", headers: ORIGIN
    assert_response :not_found
  end

  test "a refusal names the fields" do
    connect!(@member)
    add(label: " ", unit_euros: "abc")
    assert_response :unprocessable_content
    assert_equal %w[label unit_euros], body.dig("error", "fields").keys
  end

  test "without Administratif, a contact of the hub cannot be picked" do
    contact = @hub.contacts.create!(kind: "organisation", organisation_name: "Contact Exemple")
    connect!(@member)
    add(supplier_contact_id: contact.id)
    assert_nil body.dig("budget_line", "supplier")
    get "/api/v1/my/administration/budget_lines", params: { project_id: @session.id }
    assert_response :forbidden
  end

  test "someone outside the session neither reads nor writes" do
    @session.project_memberships.where(user: @member).destroy_all
    connect!(@member)
    get "/api/v1/my/academy/sessions/#{@list.id}/budget"
    assert_response :not_found
    add
    assert_response :not_found
  end

  test "Administratif lists the open costs; the expense keeps the one it pays" do
    connect!(@admin)
    @admin.interface_grants.find_or_create_by!(hub: @hub, interface: "administratio")
    add
    id = body.dig("budget_line", "id")
    get "/api/v1/my/administration/budget_lines", params: { project_id: @session.id }
    assert_equal [ [ id, 15_000 ] ], body["budget_lines"].map { |l| l.values_at("id", "remaining_cents") }

    post "/api/v1/my/administration/expenses", headers: ORIGIN, as: :json, params: {
      name: "Facture plants", amount_euros: "162", vat_rate: "21", payment_type: "bank_transfer", status: "processing", invoice_date: "2027-03-02",
      allocations_attributes: [ { project_id: @session.id, amount_euros: "162", budget_line_id: id, budget_line_settled: true } ]
    }
    assert_response :created
    expense = @hub.expenses.order(:id).last
    assert_equal id, expense.allocations.sole.budget_line_id
    get "/api/v1/my/administration/budget_lines", params: { project_id: @session.id }
    assert_empty body["budget_lines"]
    get "/api/v1/my/administration/budget_lines", params: { project_id: @session.id, expense_id: expense.id }
    assert_equal [ id ], body["budget_lines"].map { |l| l["id"] }
    assert_equal "done", read_budget["scenarios"].last["rows"].sole["state"]
  end
end
