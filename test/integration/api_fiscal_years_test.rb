require "test_helper"

# Audit comptable 2026-10-20 (priorité 2) — les exercices par l'API : mêmes
# gestes et mêmes refus que l'écran « Exercices ».
class ApiFiscalYearsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de wallonie
    @member = users(:two) # simple membre de wallonie
    grant!(@admin, :administratio, hub: @hub)
    grant!(@member, :administratio, hub: @hub)
    @auth = bearer(@admin, %w[administratio])
    @structure = Structure.default_for(@hub)
    Current.user = @admin
    @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "100", vat_rate: "21",
                          status: "processing", invoice_date: Date.new(2025, 3, 2))
    Current.reset
  end

  def y2025 = FiscalYear.find_by!(structure: @structure, starts_on: Date.new(2025, 1, 1))

  test "index lists the years (created on demand), show gives the bilan and the checks" do
    get "/api/v1/administratio/fiscal-years", headers: @auth, params: { structure_id: @structure.id }
    assert_response :success
    years = response.parsed_body["fiscal_years"]
    row = years.find { |y| y["label"] == "2025" }
    assert_equal [ "open", 10_000 ], [ row["status"], row["expenses_cents"] ]

    get "/api/v1/administratio/fiscal-years/#{row["id"]}", headers: @auth
    assert_response :success
    body = response.parsed_body["fiscal_year"]
    assert_equal 12_100, body.dig("summary", "debts", "total_cents")
    assert_equal [ "missing_documents_expenses" ], body["checks"].map { |c| c["key"] }
    assert body["closable"]
  end

  test "close freezes the year, reopen needs a reason; members are refused" do
    get "/api/v1/administratio/fiscal-years", headers: @auth

    post "/api/v1/administratio/fiscal-years/#{y2025.id}/close", headers: bearer(@member, %w[administratio])
    assert_response :forbidden

    post "/api/v1/administratio/fiscal-years/#{y2025.id}/close", headers: @auth
    assert_response :success
    assert_equal "closed", response.parsed_body.dig("fiscal_year", "status")
    assert y2025.closed?

    record = @hub.expenses.first
    delete "/api/v1/administratio/expenses/#{record.id}", headers: @auth, params: { reason: "doublon" }
    assert_response :unprocessable_content
    assert Expense.exists?(record.id)

    post "/api/v1/administratio/fiscal-years/#{y2025.id}/close", headers: @auth
    assert_equal "already_closed", response.parsed_body.dig("error", "code")

    post "/api/v1/administratio/fiscal-years/#{y2025.id}/reopen", headers: @auth
    assert_response :unprocessable_content
    post "/api/v1/administratio/fiscal-years/#{y2025.id}/reopen", headers: @auth, params: { reason: "Facture oubliée" }
    assert_response :success
    assert y2025.reload.open?

    get "/api/v1/administratio/journal", headers: @auth, params: { auditable_type: "FiscalYear", auditable_id: y2025.id }
    assert_equal %w[reopened closed], response.parsed_body["events"].map { |e| e["action"] }
  end

  test "close refuses while a blocking check is open" do
    @hub.expenses.create!(name: "Prévue", amount_excl_vat_euros: "10", vat_rate: "21", status: "planned", invoice_date: Date.new(2025, 5, 1))
    get "/api/v1/administratio/fiscal-years", headers: @auth
    post "/api/v1/administratio/fiscal-years/#{y2025.id}/close", headers: @auth
    assert_response :unprocessable_content
    assert_equal "not_closable", response.parsed_body.dig("error", "code")
    assert_equal [ "planned_expenses" ], response.parsed_body.dig("error", "blocking").map { |c| c["key"] }
  end

  test "another hub's year is not found" do
    other = hubs(:catalunya)
    year = other.fiscal_years.create!(structure: Structure.default_for(other) || other.structures.create!(name: "X"),
                                      starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    get "/api/v1/administratio/fiscal-years/#{year.id}", headers: @auth
    assert_response :not_found
  end

  private

  test "show gives the legal accounts; PATCH fills the annex (admins, open years); comptes returns the PDF" do
    get "/api/v1/administratio/fiscal-years", headers: @auth
    get "/api/v1/administratio/fiscal-years/#{y2025.id}", headers: @auth
    legal = response.parsed_body.dig("fiscal_year", "legal")
    assert_equal 10_000, legal.dig("expenses", "services_biens_divers")
    assert_equal 12_100, legal.dig("patrimoine", "dettes", "dettes_fournisseurs")

    patch "/api/v1/administratio/fiscal-years/#{y2025.id}", headers: bearer(@member, %w[administratio]), params: { informations: "x" }
    assert_response :forbidden

    patch "/api/v1/administratio/fiscal-years/#{y2025.id}", headers: @auth,
          params: { patrimoine: { machines: 80_000 }, regles_evaluation: "Règles maison" }, as: :json
    assert_response :success
    body = response.parsed_body["fiscal_year"]
    assert_equal 80_000, body.dig("legal", "patrimoine", "avoirs", "machines")
    assert_equal "Règles maison", body.dig("legal", "regles_evaluation")

    get "/api/v1/administratio/fiscal-years/#{y2025.id}/accounts", headers: @auth
    assert_response :success
    assert_equal "application/pdf", response.media_type

    post "/api/v1/administratio/fiscal-years/#{y2025.id}/close", headers: @auth
    patch "/api/v1/administratio/fiscal-years/#{y2025.id}", headers: @auth, params: { informations: "trop tard" }
    assert_response :unprocessable_content
    assert_equal "closed", response.parsed_body.dig("error", "code")
  end

  test "a revenue carries its legal rubric through the API" do
    post "/api/v1/administratio/revenues", headers: @auth, as: :json,
         params: { name: "Cotisation", category: "Cotisations", amount_excl_vat_cents: 2_000, vat_rate: "0", status: "received", date: "2025-05-01" }
    assert_response :created
    assert_equal "cotisations", response.parsed_body.dig("revenue", "legal_rubric")
  end

  test "PATCH records the approval of a closed year (AG, discharge, filing)" do
    get "/api/v1/administratio/fiscal-years", headers: @auth
    assembly = @hub.general_assemblies.create!(structure: @structure, held_on: Date.new(2026, 6, 13))
    patch "/api/v1/administratio/fiscal-years/#{y2025.id}", headers: @auth, as: :json, params: { approved_by_assembly_id: assembly.id }
    assert_equal "not_closed", response.parsed_body.dig("error", "code")

    post "/api/v1/administratio/fiscal-years/#{y2025.id}/close", headers: @auth
    patch "/api/v1/administratio/fiscal-years/#{y2025.id}", headers: @auth, as: :json,
          params: { approved_by_assembly_id: assembly.id, discharge_granted: true, filed_on: "2026-07-01" }
    assert_response :success
    body = response.parsed_body["fiscal_year"]
    assert_equal [ "filed", true, assembly.id ], body.values_at("approval_stage", "discharge_granted", "approved_by_assembly_id")

    delete "/api/v1/administratio/general_assemblies/#{assembly.id}", headers: @auth
    assert_response :unprocessable_content
  end

  def bearer(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "exercices-#{SecureRandom.hex(3)}", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end
end
