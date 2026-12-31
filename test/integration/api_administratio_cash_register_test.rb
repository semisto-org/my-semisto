require "test_helper"

# A7 — Administratif › Caisse en API, jumeau de l'écran v1
# (`Administratio::CaisseController`) : la caisse d'une structure, son solde
# (somme signée en cents de TOUS ses mouvements), les entrées et les sorties,
# et les mouvements de l'exercice avec leurs totaux. La saisie passe par
# `/administratio/transactions`, avec le verrou d'exercice du modèle.
class ApiAdministratioCashRegisterTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "caisse", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @structure = Structure.default_for(@hub)
    @cash_register = CashAccount.cash_register_for(@hub, structure: @structure)
  end

  def transaction(euros, direction, date: Date.new(2026, 3, 10), cash_register: @cash_register, **attrs)
    cash_register.transactions.create!(date: date, amount_euros: euros, direction: direction, counterpart: "Exemple", **attrs)
  end

  def cash = response.parsed_body["cash"]
  def code = response.parsed_body.dig("error", "code")

  test "sans jeton : 401 ; sans le scope administratio : 403" do
    get "/api/v1/administratio/cash"
    assert_response :unauthorized
    other = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/cash", headers: { "Authorization" => "Bearer #{other.raw_token}" }
    assert_response :forbidden
  end

  test "le solde au cent : toutes les périodes ; les mouvements et leurs totaux, ceux de l'exercice" do
    transaction("100,10", "in")
    transaction("0,20", "out")
    transaction("33,33", "out", date: Date.new(2025, 12, 31))
    transaction("0,01", "in", date: Date.new(2025, 1, 1))

    get "/api/v1/administratio/cash", params: { year: 2026 }, headers: @auth
    assert_response :success
    assert_equal [ @cash_register.id, @structure.id ], cash.values_at("id", "structure_id")
    # 10 010 − 20 − 3 333 + 1 : la somme signée, exacte au cent.
    assert_equal [ 6_658, 10_011, 3_353 ], cash.values_at("balance_cents", "total_in_cents", "total_out_cents")
    assert_equal({ "from" => "2026-01-01", "to" => "2026-12-31" }, cash["period"])
    assert_equal({ "count" => 2, "in_cents" => 10_010, "out_cents" => 20, "net_cents" => 9_990 }, cash["period_totals"])
    assert_equal [ -20, 10_010 ].sort, cash["movements"].map { _1["amount_cents"] }.sort
    assert_equal %w[in out].sort, cash["movements"].map { _1["direction"] }.sort

    get "/api/v1/administratio/cash", headers: @auth
    assert_equal 4, cash.dig("period_totals", "count"), "sans year : toutes les dates"
    assert_nil cash["period"]
  end

  test "l'exercice d'une structure qui n'est pas civil" do
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 7, 1), ends_on: Date.new(2026, 6, 30))
    transaction("1", "in", date: Date.new(2025, 6, 30))
    transaction("2", "in", date: Date.new(2025, 7, 1))
    transaction("4", "in", date: Date.new(2026, 6, 30))
    get "/api/v1/administratio/cash", params: { year: 2025 }, headers: @auth
    assert_equal({ "from" => "2025-07-01", "to" => "2026-06-30" }, cash["period"])
    assert_equal 600, cash.dig("period_totals", "in_cents")
  end

  test "une caisse par structure, créée à la demande ; une structure d'un autre hub n'existe pas" do
    other = @hub.structures.create!(name: "Autre structure")
    transaction("5", "in")
    get "/api/v1/administratio/cash", params: { structure_id: other.id }, headers: @auth
    assert_response :success
    assert_equal other.id, cash["structure_id"]
    assert_not_equal @cash_register.id, cash["id"]
    assert_equal [ 0, [] ], cash.values_at("balance_cents", "movements")

    foreign = @other_hub.structures.create!(name: "Ailleurs")
    get "/api/v1/administratio/cash", params: { structure_id: foreign.id }, headers: @auth
    assert_response :not_found
  end

  test "rien d'un autre hub : sa caisse ne compte pas dans la nôtre" do
    transaction("5", "in")
    elsewhere = CashAccount.cash_register_for(@other_hub)
    elsewhere.transactions.create!(date: Date.new(2026, 3, 10), amount_euros: "999", direction: "in", counterpart: "Ailleurs")
    get "/api/v1/administratio/cash", headers: @auth
    assert_equal 500, cash["balance_cents"]
    assert_equal 1, cash["movements"].size
  end

  test "sans pagination : plafonné, et les totaux comptent tout" do
    3.times { transaction("1", "in") }
    Api::V1::Administratio::CaisseController.cap = 2
    get "/api/v1/administratio/cash", params: { year: 2026 }, headers: @auth
    assert_equal [ 2, true, 3, 300 ], [ cash["movements"].size, cash["capped"], cash.dig("period_totals", "count"), cash["balance_cents"] ]
  ensure
    Api::V1::Administratio::CaisseController.cap = Api::V1::Administratio::CaisseController::CAP
  end

  test "chaque mouvement dit ce que l'écran refuse d'y changer" do
    free = transaction("5", "in")
    bank = transaction("6", "out", bank_ref: "EXTRAIT-1")
    record = transaction("7", "out", source: "cash_expense")
    former = transaction("1", "in", date: Date.new(2025, 6, 1)) # posé avant la clôture
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")
    get "/api/v1/administratio/cash", headers: @auth
    by_id = cash["movements"].index_by { _1["id"] }
    assert_equal [ nil, true, false ], by_id[free.id].values_at("frozen", "deletable", "fiscal_locked")
    assert_equal "bank", by_id[bank.id]["frozen"]
    assert_equal [ "cash_piece", false ], by_id[record.id].values_at("frozen", "deletable")
    assert by_id[former.id]["fiscal_locked"]
  end

  test "la saisie rapide : un mouvement de caisse par /transactions ; un exercice clôturé le refuse en le nommant" do
    post "/api/v1/administratio/transactions", params: { cash_account_id: @cash_register.id, amount_euros: "12,34", direction: "out",
                                                         date: "2026-03-11", counterpart: "Papeterie Exemple" }, headers: @auth, as: :json
    assert_response :created
    get "/api/v1/administratio/cash", headers: @auth
    assert_equal(-1_234, cash["balance_cents"])

    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")
    post "/api/v1/administratio/transactions", params: { cash_account_id: @cash_register.id, amount_euros: "1", direction: "in",
                                                         date: "2025-12-31", counterpart: "Exemple" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    assert response.parsed_body.dig("error", "messages").any?
    assert_equal 1, @cash_register.transactions.count

    # Une saisie simplement invalide garde son code d'avant.
    post "/api/v1/administratio/transactions", params: { cash_account_id: @cash_register.id, amount_euros: "0", direction: "in",
                                                         date: "2026-03-11" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid", code
  end

  test "chaque mouvement porte sa catégorie, la colonne Catégorie de la v1" do
    tx = transaction("5", "out", category: "Fournitures")
    get "/api/v1/administratio/cash", headers: @auth
    assert_equal "Fournitures", cash["movements"].find { _1["id"] == tx.id }["category"]
  end

  test "un mouvement rapproché porte sa pièce : type, id, nom entier et la cible du badge v1" do
    name = "Achat de plants pour la forêt comestible du verger nord"
    expense = @hub.expenses.create!(name: name, supplier: "Pépinière Exemple", amount_excl_vat_euros: "5", vat_rate: "exempt",
                                    status: "planned", payment_type: "cash", invoice_date: Date.new(2026, 3, 10), structure: @structure)
    tx = transaction("5", "out")
    tx.reconcile_with!(expense)
    free = transaction("1", "in")

    get "/api/v1/administratio/cash", headers: @auth
    by_id = cash["movements"].index_by { _1["id"] }
    assert_equal({ "type" => "Expense", "id" => expense.id, "name" => name,
                   "url" => "/app/administration/expenses?record=#{expense.id}" },
                 by_id[tx.id]["reconciled_document"])
    assert_nil by_id[free.id]["reconciled_document"]
  end

  test "un mouvement d'un exercice clôturé n'est pas supprimable, et sa suppression refusée le nomme" do
    former = transaction("3", "in", date: Date.new(2025, 6, 1))
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")
    get "/api/v1/administratio/cash", headers: @auth
    row = cash["movements"].find { _1["id"] == former.id }
    assert_equal [ true, false ], row.values_at("fiscal_locked", "deletable")

    delete "/api/v1/administratio/transactions/#{former.id}", params: { reason: "Doublon" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    assert Transaction.exists?(former.id)

    # Un refus pour une autre raison garde son code.
    record = transaction("2", "out", source: "cash_expense")
    delete "/api/v1/administratio/transactions/#{record.id}", params: { reason: "Doublon" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "undeletable", code
  end

  test "la saisie : un cash_account_id introuvable dans le hub est un 404, rien ne s'écrit" do
    elsewhere = CashAccount.cash_register_for(@other_hub)
    [ elsewhere.id, 0 ].each do |id|
      post "/api/v1/administratio/transactions", params: { cash_account_id: id, amount_euros: "7", direction: "in",
                                                           date: "2026-03-11", counterpart: "Exemple" }, headers: @auth, as: :json
      assert_response :not_found
    end
    assert_equal 0, elsewhere.transactions.count
    assert_equal 0, @cash_register.transactions.count

    # Sans cash_account_id : la caisse du hub, comme avant.
    post "/api/v1/administratio/transactions", params: { amount_euros: "7", direction: "in", date: "2026-03-11", counterpart: "Exemple" },
                                               headers: @auth, as: :json
    assert_response :created
  end

  test "le schéma OpenAPI publie la caisse" do
    get "/api/v1/openapi.json", headers: @auth
    assert response.parsed_body.dig("paths", "/administratio/cash", "get")
  end
end
