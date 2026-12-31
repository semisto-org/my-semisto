require "test_helper"

# Surface API recettes + grand livre/rapprochement (mandat autonomie 2026-07-22) :
# hub-scopé, scope `administratio`, montants en cents, lignes multi-taux.
class ApiAdministratioRevenuesTransactionsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub) # ISC-372
    @token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @cash_register = CashAccount.cash_register_for(@hub)
  end

  test "requires the administratio scope" do
    get "/api/v1/administratio/revenues"
    assert_response :unauthorized
    projecto = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/transactions", headers: { "Authorization" => "Bearer #{projecto.raw_token}" }
    assert_response :forbidden
  end

  test "creates a multi-rate revenue with lines (cents, server-computed totals)" do
    project = @hub.projects.create!(name: "CFC test", kind: "academy", creator: @user, status: "active")
    post "/api/v1/administratio/revenues", headers: @auth, params: {
      name: "Vente shop — API", category: "Ventes", status: "received",
      date: "2026-05-07", received_at: "2026-05-07", project_id: project.id,
      lines_attributes: [
        { label: "Produit", amount_excl_vat_cents: 4623, vat_rate: "6" },
        { label: "Livraison", amount_excl_vat_cents: 289, vat_rate: "21" }
      ]
    }, as: :json
    assert_response :created
    body = JSON.parse(response.body)["revenue"]
    assert_equal "multi", body["vat_rate"]
    assert_equal 5250, body["total_incl_vat_cents"]
    assert_equal 2, body["lines"].size
    # project_id seul (client existant) → ventilation à 100 % du HT, lisible dans la réponse.
    alloc = Revenue.find(body["id"]).allocations.sole
    assert_equal [ { "id" => alloc.id, "project_id" => project.id, "amount_cents" => 4912, "note" => "" } ], body["allocations"]

    # L'id servi permet de DÉPLACER la ventilation vers un autre projet (le
    # formulaire le fait ; sans l'id, l'API ne pouvait qu'en ajouter).
    other = @hub.projects.create!(name: "Autre", kind: "circle", creator: @user, status: "active")
    patch "/api/v1/administratio/revenues/#{body["id"]}", headers: @auth, params: {
      allocations_attributes: [ { id: alloc.id, project_id: other.id } ]
    }, as: :json
    assert_response :success
    assert_equal [ other.id ], JSON.parse(response.body)["revenue"]["allocations"].map { |a| a["project_id"] }
  end

  test "rejects a foreign project on create" do
    foreign = @other_hub.projects.create!(name: "Ailleurs", kind: "circle", creator: @user, status: "active")
    post "/api/v1/administratio/revenues", headers: @auth,
      params: { name: "X", status: "received", amount_excl_vat_cents: 100, vat_rate: "0", project_id: foreign.id }, as: :json
    assert_response :unprocessable_content
  end

  # #676 — pagination par décalage, miroir du test dépenses.
  test "revenues index paginates with limit and offset" do
    3.times { |i| @hub.revenues.create!(name: "Page #{i}", vat_rate: "21", amount_excl_vat_cents: 100 + i) }

    get "/api/v1/administratio/revenues", headers: @auth, params: { limit: 2 }
    first = JSON.parse(response.body)["revenues"].map { |r| r["id"] }
    assert_equal 2, first.size

    get "/api/v1/administratio/revenues", headers: @auth, params: { limit: 2, offset: 2 }
    second = JSON.parse(response.body)["revenues"].map { |r| r["id"] }
    assert_empty first & second
  end

  test "hub isolation on revenues show" do
    foreign = @other_hub.revenues.create!(name: "Étranger", vat_rate: "0", amount_excl_vat_cents: 500)
    get "/api/v1/administratio/revenues/#{foreign.id}", headers: @auth
    assert_response :not_found
  end

  test "lists, filters and shows transactions" do
    tx = @cash_register.transactions.create!(date: Date.new(2026, 5, 2), amount_cents: -1100,
      counterpart: "EUR", memo: "FACEBK *X", source: "manual", status: "unmatched", currency: "EUR")
    get "/api/v1/administratio/transactions", headers: @auth, params: { q: "FACEBK", status: "unmatched" }
    assert_response :success
    ids = JSON.parse(response.body)["transactions"].map { |t| t["id"] }
    assert_includes ids, tx.id

    get "/api/v1/administratio/transactions/#{tx.id}", headers: @auth
    assert_equal "FACEBK *X", JSON.parse(response.body).dig("transaction", "memo")
  end

  test "reconcile, unreconcile, ignore, restore via the API" do
    tx = @cash_register.transactions.create!(date: Date.current, amount_cents: 12_100,
      counterpart: "CLIENT", source: "manual", status: "unmatched", currency: "EUR")
    revenue = @hub.revenues.create!(name: "Vente", vat_rate: "21", amount_excl_vat_cents: 10_000, status: "confirmed")

    post "/api/v1/administratio/transactions/#{tx.id}/reconcile", headers: @auth,
      params: { document_type: "Revenue", document_id: revenue.id }, as: :json
    assert_response :success
    assert_equal "matched", tx.reload.status
    assert_equal revenue, tx.reconciled_document
    assert_equal "received", revenue.reload.status # invariant reconcile_with!

    # Une pièce déjà rapprochée est refusée sur une autre transaction.
    tx2 = @cash_register.transactions.create!(date: Date.current, amount_cents: 12_100,
      counterpart: "CLIENT2", source: "manual", status: "unmatched", currency: "EUR")
    post "/api/v1/administratio/transactions/#{tx2.id}/reconcile", headers: @auth,
      params: { document_type: "Revenue", document_id: revenue.id }, as: :json
    assert_response :unprocessable_content

    # …sauf en paiement partiel explicite (une pièce soldée par plusieurs virements).
    post "/api/v1/administratio/transactions/#{tx2.id}/reconcile", headers: @auth,
      params: { document_type: "Revenue", document_id: revenue.id, partial: true }, as: :json
    assert_response :success
    assert_equal revenue, tx2.reload.reconciled_document

    delete "/api/v1/administratio/transactions/#{tx.id}/reconcile", headers: @auth
    assert_response :success
    assert_nil tx.reload.reconciled_document_id

    post "/api/v1/administratio/transactions/#{tx.id}/ignore", headers: @auth
    assert_equal "ignored", tx.reload.status
    post "/api/v1/administratio/transactions/#{tx.id}/restore", headers: @auth
    assert_equal "unmatched", tx.reload.status
  end

  # 2026-10-22 — payer la TVA règle la déclaration déposée : aucune dépense.
  test "reconcile a VAT payment with its filed declaration, proposed by the engine" do
    bank = @hub.cash_accounts.create!(name: "Triodos", kind: "bank")
    declaration = @hub.vat_declarations.create!(structure: structures(:semisto_asbl), year: 2026, quarter: 2,
                                                filed_on: Date.new(2026, 7, 20), balance_cents: 35_617)
    tx = bank.transactions.create!(date: Date.new(2026, 7, 23), amount_cents: -35_617, counterpart: "Recettes TVA 2026",
                                     source: "manual", status: "unmatched", currency: "EUR")

    get "/api/v1/administratio/transactions/#{tx.id}/proposals", headers: @auth
    proposal = response.parsed_body["propositions"].sole
    assert_equal [ "vat_declaration", declaration.id, true ], proposal.values_at("kind", "id", "obvious")
    assert_equal({ "document_type" => "VatDeclaration", "document_id" => declaration.id }, proposal.dig("action", "params"))

    post "/api/v1/administratio/transactions/#{tx.id}/reconcile", headers: @auth,
      params: proposal.dig("action", "params"), as: :json
    assert_response :success
    assert_equal "VatDeclaration", response.parsed_body.dig("transaction", "reconciled_document_type")
    assert_equal Date.new(2026, 7, 23), declaration.reload.paid_on
  end

  test "cannot reconcile with a document of another hub" do
    tx = @cash_register.transactions.create!(date: Date.current, amount_cents: 500,
      counterpart: "X", source: "manual", status: "unmatched", currency: "EUR")
    foreign = @other_hub.revenues.create!(name: "Étranger", vat_rate: "0", amount_excl_vat_cents: 500)
    post "/api/v1/administratio/transactions/#{tx.id}/reconcile", headers: @auth,
      params: { document_type: "Revenue", document_id: foreign.id }, as: :json
    assert_response :unprocessable_content
    assert_nil tx.reload.reconciled_document_id
  end

  test "structures : index API et structure_id sur une pièce" do
    get "/api/v1/administratio/structures", headers: @auth
    assert_response :success
    names = JSON.parse(response.body)["structures"].map { |st| st["name"] }
    assert_includes names, "Semisto ASBL"

    yggdrasil = structures(:yggdrasil)
    post "/api/v1/administratio/revenues", headers: @auth, params: {
      name: "Vente pépinière", status: "received", vat_rate: "0",
      amount_excl_vat_cents: 4_000, structure_id: yggdrasil.id
    }, as: :json
    assert_response :created
    assert_equal yggdrasil.id, JSON.parse(response.body).dig("revenue", "structure_id")

    # Structure d'un autre hub refusée.
    post "/api/v1/administratio/revenues", headers: @auth, params: {
      name: "X", status: "received", vat_rate: "0", amount_excl_vat_cents: 100,
      structure_id: structures(:catalunya_default).id
    }, as: :json
    assert_response :unprocessable_content
  end

  # Arrondi TVA (2026-10-20) — un TTC envoyé sans HT fait foi.
  test "a revenue sent with its total incl. VAT keeps it to the cent" do
    post "/api/v1/administratio/revenues", headers: @auth, params: {
      name: "Formation", status: "received", vat_rate: "21", total_incl_vat_cents: 10_000
    }, as: :json
    assert_response :created
    body = JSON.parse(response.body)["revenue"]
    assert body["vat_included"]
    assert_equal [ 8_264, 1_736, 10_000 ], body.values_at("amount_excl_vat_cents", "vat_cents", "total_incl_vat_cents")

    patch "/api/v1/administratio/revenues/#{body["id"]}", headers: @auth, params: { amount_excl_vat_cents: 5_000 }, as: :json
    body = JSON.parse(response.body)["revenue"]
    assert_not body["vat_included"]
    assert_equal 6_050, body["total_incl_vat_cents"]
  end
end
