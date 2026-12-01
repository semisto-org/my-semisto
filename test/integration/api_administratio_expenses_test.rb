require "test_helper"

# Surface API dédiée d'Administratio (ISC-224/225) : les dépenses ne sont pas des
# recordables, elles ont leur namespace, derrière le scope `administratio` et
# l'isolation par hub.
class ApiAdministratioExpensesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub) # ISC-372 — le jeton ne vaut que si son porteur a le grant
    @token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @expense = @hub.expenses.create!(name: "Terreau", supplier: "Fournisseur", vat_rate: "21",
                                     amount_excl_vat_cents: 10_000, invoice_date: Date.new(2026, 6, 1))
  end

  # ── Auth & scope ───────────────────────────────────────────────────────────

  test "requires a valid token" do
    get "/api/v1/administratio/expenses"
    assert_response :unauthorized
  end

  test "refuses a token without the administratio scope" do
    projecto = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/expenses", headers: { "Authorization" => "Bearer #{projecto.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  # ── Lecture ────────────────────────────────────────────────────────────────

  test "serves allocation ids so a client can move a ventilation to another project" do
    a = @hub.projects.create!(name: "Focus A", kind: "academy", creator: @user, status: "active")
    b = @hub.projects.create!(name: "Focus B", kind: "academy", creator: @user, status: "active")
    @expense.update!(project_id: a.id)
    alloc = @expense.allocations.sole

    get "/api/v1/administratio/expenses/#{@expense.id}", headers: @auth
    assert_equal alloc.id, JSON.parse(response.body).dig("expense", "allocations", 0, "id")

    patch "/api/v1/administratio/expenses/#{@expense.id}", headers: @auth,
          params: { allocations_attributes: [ { id: alloc.id, project_id: b.id } ] }, as: :json
    assert_response :success
    assert_equal [ b.id ], @expense.reload.allocations.map(&:project_id)
    assert_equal b.id, @expense.project_id
  end


  test "lists the expenses of the current hub" do
    get "/api/v1/administratio/expenses", headers: @auth
    assert_response :success
    ids = JSON.parse(response.body)["expenses"].map { |e| e["id"] }
    assert_includes ids, @expense.id
  end

  # #676 — l'index pagine par décalage : sans offset, une sonde qui itère
  # au-delà de la première page relit toujours les mêmes lignes.
  test "paginates with limit and offset, no overlap between pages" do
    3.times { |i| @hub.expenses.create!(name: "Page #{i}", vat_rate: "21", amount_excl_vat_cents: 100 + i) }

    get "/api/v1/administratio/expenses", headers: @auth, params: { limit: 2 }
    first = JSON.parse(response.body)["expenses"].map { |e| e["id"] }
    assert_equal 2, first.size

    get "/api/v1/administratio/expenses", headers: @auth, params: { limit: 2, offset: 2 }
    second = JSON.parse(response.body)["expenses"].map { |e| e["id"] }
    assert_equal 2, second.size
    assert_empty first & second

    get "/api/v1/administratio/expenses", headers: @auth, params: { limit: 2, offset: -5 }
    assert_response :success # offset négatif ramené à 0
  end

  test "hub isolation: an expense of another hub is invisible in the index and 404 on show" do
    foreign = @other_hub.expenses.create!(name: "Étranger", vat_rate: "21", amount_excl_vat_cents: 500)

    get "/api/v1/administratio/expenses", headers: @auth
    assert_not_includes JSON.parse(response.body)["expenses"].map { |e| e["id"] }, foreign.id

    get "/api/v1/administratio/expenses/#{foreign.id}", headers: @auth
    assert_response :not_found
  end

  test "shows a full expense with computed totals" do
    get "/api/v1/administratio/expenses/#{@expense.id}", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)["expense"]
    assert_equal 10_000, body["amount_excl_vat_cents"]
    assert_equal 2_100, body["vat_cents"]
    assert_equal 12_100, body["total_incl_vat_cents"]
    assert_equal false, body["document_attached"]
  end

  test "filters by status, invoice date range and external_ref" do
    paid = @hub.expenses.create!(name: "Payée", vat_rate: "21", amount_excl_vat_cents: 100,
                                 status: "paid", invoice_date: Date.new(2026, 1, 15),
                                 external_ref: "billit:4242")

    get "/api/v1/administratio/expenses", params: { status: "paid" }, headers: @auth
    assert_equal [ paid.id ], JSON.parse(response.body)["expenses"].map { |e| e["id"] }

    get "/api/v1/administratio/expenses", params: { from: "2026-05-01" }, headers: @auth
    assert_equal [ @expense.id ], JSON.parse(response.body)["expenses"].map { |e| e["id"] }

    get "/api/v1/administratio/expenses", params: { to: "2026-02-01" }, headers: @auth
    assert_equal [ paid.id ], JSON.parse(response.body)["expenses"].map { |e| e["id"] }

    # Idempotence des imports : la routine retrouve sa dépense par son marqueur.
    get "/api/v1/administratio/expenses", params: { external_ref: "billit:4242" }, headers: @auth
    assert_equal [ paid.id ], JSON.parse(response.body)["expenses"].map { |e| e["id"] }
  end

  # ── Écriture ───────────────────────────────────────────────────────────────

  test "creates an expense and derives VAT and total server-side" do
    assert_difference -> { @hub.expenses.count }, 1 do
      post "/api/v1/administratio/expenses",
           params: { name: "Facture Peppol", supplier: "ACME", expense_type: "merchandise",
                     status: "ready_for_payment", vat_rate: "6", amount_excl_vat_cents: 20_000,
                     invoice_date: "2026-07-01", external_ref: "billit:99", notes: "Import auto" },
           headers: @auth
    end
    assert_response :created
    body = JSON.parse(response.body)["expense"]
    assert_equal 1_200, body["vat_cents"]
    assert_equal 21_200, body["total_incl_vat_cents"]
    assert_equal "billit:99", body["external_ref"]
    assert_equal "Import auto", body["notes"]
  end

  test "creating with an invalid vat rate returns 422" do
    post "/api/v1/administratio/expenses",
         params: { name: "Bad", vat_rate: "999", amount_excl_vat_cents: 100 }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")
  end

  test "creating with a foreign-hub reference is refused (hub isolation)" do
    foreign_pole = @other_hub.poles.create!(label: "Pôle étranger")
    post "/api/v1/administratio/expenses",
         params: { name: "Fuite", vat_rate: "21", amount_excl_vat_cents: 100, pole_id: foreign_pole.id },
         headers: @auth
    assert_response :unprocessable_content
    assert_equal 0, @hub.expenses.where(name: "Fuite").count
  end

  test "updates an expense" do
    patch "/api/v1/administratio/expenses/#{@expense.id}",
          params: { status: "paid", payment_date: "2026-07-10", amount_excl_vat_cents: 30_000 },
          headers: @auth
    assert_response :success
    assert_equal "paid", @expense.reload.status
    assert_equal 36_300, @expense.total_incl_vat_cents
  end

  test "cannot update an expense of another hub" do
    foreign = @other_hub.expenses.create!(name: "Étranger", vat_rate: "21", amount_excl_vat_cents: 500)
    patch "/api/v1/administratio/expenses/#{foreign.id}", params: { status: "paid" }, headers: @auth
    assert_response :not_found
    assert_equal "processing", foreign.reload.status
  end

  # ── Justificatif (multipart) ───────────────────────────────────────────────

  test "attaches the receipt as multipart on create" do
    file = Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.4 fake"), "application/pdf", original_filename: "facture.pdf")
    post "/api/v1/administratio/expenses",
         params: { name: "Avec justificatif", vat_rate: "21", amount_excl_vat_cents: 100, document: file },
         headers: @auth
    assert_response :created
    body = JSON.parse(response.body)["expense"]
    assert body["document_attached"]
    assert_equal "facture.pdf", body["document_filename"]
    assert Expense.find(body["id"]).document.attached?
  end

  test "attaches the receipt as multipart on update" do
    file = Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.4 fake"), "application/pdf", original_filename: "recu.pdf")
    patch "/api/v1/administratio/expenses/#{@expense.id}", params: { document: file }, headers: @auth
    assert_response :success
    assert @expense.reload.document.attached?
  end

  # #389 — `documents[]` (multi) coexiste avec `document` (compat mono).
  test "attaches several receipts as multipart via documents[]" do
    files = %w[facture.pdf preuve.pdf].map do |name|
      Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.4 fake"), "application/pdf", original_filename: name)
    end
    post "/api/v1/administratio/expenses",
         params: { name: "Multi pièces", vat_rate: "21", amount_excl_vat_cents: 100, documents: files },
         headers: @auth
    assert_response :created
    body = JSON.parse(response.body)["expense"]
    expense = Expense.find(body["id"])
    assert_equal %w[facture.pdf preuve.pdf], expense.documents.attachments.map { |a| a.filename.to_s }
    # Le serializer expose la liste ET garde la compat mono sur la 1re pièce.
    assert_equal 2, body["documents"].size
    assert_equal "facture.pdf", body["documents"].first["filename"]
    assert body["document_attached"]
    assert_equal "facture.pdf", body["document_filename"]
  end

  test "document (compat) and documents[] feed the same collection" do
    legacy = Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.4 a"), "application/pdf", original_filename: "compat.pdf")
    multi  = Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.4 b"), "application/pdf", original_filename: "multi.pdf")
    patch "/api/v1/administratio/expenses/#{@expense.id}",
          params: { document: legacy, documents: [ multi ] }, headers: @auth
    assert_response :success
    assert_equal %w[compat.pdf multi.pdf], @expense.reload.documents.attachments.map { |a| a.filename.to_s }
  end

  # ── OpenAPI ────────────────────────────────────────────────────────────────

  test "the expense endpoints are published in the OpenAPI spec" do
    spec = OpenapiGenerator.call
    assert spec["paths"].key?("/administratio/expenses")
    assert spec["paths"]["/administratio/expenses"].key?("post")
    assert spec["paths"]["/administratio/expenses/{id}"].key?("patch")
    assert spec.dig("components", "schemas", "Expense")
  end
end
