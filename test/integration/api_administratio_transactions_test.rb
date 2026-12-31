require "test_helper"

# A5 — Administratif › Mouvements en API, jumeau du tableau v1
# (`Administratio::TransactionsController#index`, `_rangee`, `field`, le
# panneau) : onglets et compteurs, exercice, totaux, de quoi dessiner chaque
# ligne sans appel par ligne, l'édition d'une cellule et le gel d'un mouvement
# venu de la banque ou né d'une pièce payée en espèces.
class ApiAdministratioTransactionsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "mouvements", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @structure = Structure.default_for(@hub)
    @cash_register = CashAccount.cash_register_for(@hub, structure: @structure)
    @bank = @hub.cash_accounts.create!(name: "Compte courant", kind: "bank", structure: @structure)
  end

  def transaction(euros, direction, date: Date.new(2026, 3, 10), account: @cash_register, **attrs)
    account.transactions.create!(date: date, amount_euros: euros, direction: direction, counterpart: "Exemple", **attrs)
  end

  def body = response.parsed_body
  def rows = body["transactions"].index_by { _1["id"] }
  def code = body.dig("error", "code")
  def expense(name = "Plants pour la forêt comestible")
    @hub.expenses.create!(name: name, supplier: "Pépinière Exemple", amount_excl_vat_euros: "5", vat_rate: "exempt",
                          status: "planned", payment_type: "bank_transfer", invoice_date: Date.new(2026, 3, 10), structure: @structure)
  end

  def close_2025
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")
  end

  def cell(tx, field, value)
    patch "/api/v1/administratio/transactions/#{tx.id}/field", params: { field: field, value: value }, headers: @auth, as: :json
  end

  test "sans jeton : 401 ; sans le scope administratio : 403" do
    get "/api/v1/administratio/transactions"
    assert_response :unauthorized
    other = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/transactions", headers: { "Authorization" => "Bearer #{other.raw_token}" }
    assert_response :forbidden
  end

  test "les onglets du tableau v1 : compteurs sur le filtre, l'onglet choisi, les totaux au cent" do
    reconciled = transaction("5", "out", account: @bank, bank_ref: "EXTRAIT-1")
    reconciled.reconcile_with!(expense)
    transaction("100,10", "in", account: @bank, bank_ref: "EXTRAIT-2")
    transaction("0,20", "out", status: "ignored")
    transaction("7", "out", source: "cash_expense")
    transaction("1", "in", date: Date.new(2025, 12, 31))
    transaction("9", "in", account: CashAccount.cash_register_for(@other_hub))

    get "/api/v1/administratio/transactions", params: { year: 2026, all: true }, headers: @auth
    assert_response :success
    assert_equal 4, body["count_all"], "l'année 2026, rien d'un autre hub"
    assert_equal({ "to_reconcile" => 1, "reconciled" => 1, "ignored" => 1, "cash" => 1 }, body["counts_by_tab"])
    assert_equal({ "count" => 4, "credit_cents" => 10_010, "debit_cents" => 1_220 }, body["totals"])
    assert_equal [ 4, false ], [ body["transactions"].size, body["capped"] ]

    get "/api/v1/administratio/transactions", params: { year: 2026, tab: "reconciled" }, headers: @auth
    assert_equal "reconciled", body["tab"]
    assert_equal [ reconciled.id ], body["transactions"].pluck("id")
    assert_equal({ "count" => 1, "credit_cents" => 0, "debit_cents" => 500 }, body["totals"])
    assert_equal 4, body["count_all"], "les compteurs restent ceux du filtre, avant l'onglet"
  end

  test "une ligne se dessine sans appel par ligne : compte, source, sens, pièce et son lien, gel, cellules" do
    name = "Achat de plants pour la forêt comestible du verger nord"
    reconciled = transaction("5", "out", account: @bank, bank_ref: "EXTRAIT-1", category: "Plants")
    reconciled.reconcile_with!(expense(name))
    record = transaction("7", "out", source: "cash_expense")
    free = transaction("3", "in", memo: "Vente au marché")

    get "/api/v1/administratio/transactions", params: { all: true }, headers: @auth
    bank = rows[reconciled.id]
    assert_equal({ "id" => @bank.id, "name" => "Compte courant", "kind" => "bank" }, bank["cash_account"])
    assert_equal [ "bank", "out", "bank", "Plants" ], bank.values_at("source_kind", "direction", "frozen", "category")
    assert_equal({ "type" => "Expense", "id" => reconciled.reconciled_document_id, "name" => name,
                   "url" => "/app/administration/expenses?record=#{reconciled.reconciled_document_id}" },
                 bank["reconciled_document"])
    assert_equal %w[counterpart memo category], bank["edit_fields"]
    assert_equal false, bank["deletable"]

    assert_equal [ "cash", "cash_piece", false ], rows[record.id].values_at("source_kind", "frozen", "deletable")
    assert_equal %w[counterpart memo category], rows[record.id]["edit_fields"]

    open = rows[free.id]
    assert_equal [ "manual", nil, "in", true, false ], open.values_at("source_kind", "frozen", "direction", "deletable", "fiscal_locked")
    assert_equal %w[date cash_account_id counterpart memo category credit debit], open["edit_fields"]
    assert_nil open["reconciled_document"]
  end

  test "pas de requête par ligne : le nombre de requêtes ne grandit pas avec les lignes" do
    count = lambda do
      n = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| n += 1 unless p[:name] == "SCHEMA" || p[:cached] }
      get "/api/v1/administratio/transactions", params: { all: true }, headers: @auth
      ActiveSupport::Notifications.unsubscribe(subscriber)
      n
    end
    2.times { |i| transaction("1", "out", account: @bank, bank_ref: "A#{i}").reconcile_with!(expense("Pièce #{i}")) }
    before = count.call
    6.times { |i| transaction("1", "out", account: @bank, bank_ref: "B#{i}").reconcile_with!(expense("Autre #{i}")) }
    assert_equal before, count.call
  end

  test "un exercice clôturé : ligne verrouillée, seule la note bouge, ni suppression ni cellule figée" do
    former = transaction("3", "in", date: Date.new(2025, 6, 1))
    close_2025

    get "/api/v1/administratio/transactions/#{former.id}", headers: @auth
    row = body["transaction"]
    assert_equal [ true, false, %w[memo] ], row.values_at("fiscal_locked", "deletable", "edit_fields")

    cell(former, "counterpart", "Autre")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    delete "/api/v1/administratio/transactions/#{former.id}", params: { reason: "Doublon" }, headers: @auth
    assert_equal "fiscal_year_closed", code
    cell(former, "memo", "Note après clôture")
    assert_response :success
    assert_equal "Note après clôture", former.reload.memo
  end

  test "le gel, comme le panneau v1 : un mouvement de la banque garde date, sens, montant et compte (422 movement_frozen)" do
    bank = transaction("12", "out", account: @bank, bank_ref: "EXTRAIT-9")
    [ { date: "2026-04-01" }, { amount_euros: "13" }, { direction: "in" }, { cash_account_id: @cash_register.id } ].each do |change|
      patch "/api/v1/administratio/transactions/#{bank.id}", params: change, headers: @auth, as: :json
      assert_response :unprocessable_content, change.inspect
      assert_equal [ "movement_frozen", "bank" ], [ code, body.dig("error", "reason") ]
      assert body.dig("error", "fields").any?
    end
    assert_equal [ Date.new(2026, 3, 10), -1_200, @bank.id ], bank.reload.values_at(:date, :amount_cents, :cash_account_id)

    patch "/api/v1/administratio/transactions/#{bank.id}", params: { counterpart: "Fournisseur Exemple", memo: "Facture 12",
                                                                        date: "2026-03-10", amount_euros: "12", direction: "out" },
                                                             headers: @auth, as: :json
    assert_response :success, "les champs libres se corrigent ; renvoyer les valeurs figées inchangées passe"
    assert_equal "Fournisseur Exemple", bank.reload.counterpart

    record = transaction("7", "out", source: "cash_expense")
    patch "/api/v1/administratio/transactions/#{record.id}", params: { amount_euros: "8" }, headers: @auth, as: :json
    assert_equal [ "movement_frozen", "cash_piece", [ "amount" ] ], [ code, body.dig("error", "reason"), body.dig("error", "fields") ]
  end

  test "un mouvement manuel change de compte dans le hub ; un compte d'ailleurs est un 404" do
    free = transaction("4", "out")
    patch "/api/v1/administratio/transactions/#{free.id}", params: { cash_account_id: @bank.id, amount_euros: "5" }, headers: @auth, as: :json
    assert_response :success
    assert_equal [ @bank.id, -500 ], free.reload.values_at(:cash_account_id, :amount_cents)
    assert_equal "out", response.parsed_body.dig("transaction", "amount_cents").negative? ? "out" : "in",
                 "un montant seul garde le sens : une sortie reste une sortie"

    elsewhere = CashAccount.cash_register_for(@other_hub)
    patch "/api/v1/administratio/transactions/#{free.id}", params: { cash_account_id: elsewhere.id }, headers: @auth, as: :json
    assert_response :not_found
    assert_equal @bank.id, free.reload.cash_account_id
  end

  test "une cellule : liste blanche, montant et sens, date, compte, et le gel" do
    free = transaction("4", "out")
    cell(free, "credit", "12,50 €")
    assert_response :success
    assert_equal [ 1_250, "in" ], body["transaction"].values_at("amount_cents", "direction")
    cell(free, "debit", "abc")
    assert_equal [ "invalid", "debit" ], [ code, body.dig("error", "field") ]
    cell(free, "date", "2026-05-02")
    assert_equal "2026-05-02", body.dig("transaction", "date")
    cell(free, "date", "02/05/2026")
    assert_equal "invalid", code
    cell(free, "cash_account_id", @bank.id)
    assert_equal @bank.id, body.dig("transaction", "cash_account", "id")
    cell(free, "category", "  Ventes  ")
    assert_equal "Ventes", free.reload.category
    cell(free, "status", "ignored")
    assert_equal "field_not_editable", code
    assert_equal "unmatched", free.reload.status

    bank = transaction("3", "out", account: @bank, bank_ref: "EXTRAIT-3")
    %w[date cash_account_id credit debit].each do |frozen|
      cell(bank, frozen, frozen == "date" ? "2026-01-01" : "1")
      assert_equal [ "movement_frozen", [ frozen ] ], [ code, body.dig("error", "fields") ], frozen
    end
    cell(bank, "memo", "Frais bancaires")
    assert_response :success
  end

  # Règles de la page Mouvements v1 (redirigée vers l'écran React) : pas de
  # pagination, totaux en pied, recherche, compte, rien d'un autre hub.
  test "sans pagination : tous les mouvements, entrées et sorties totalisées sur tout le filtre" do
    55.times { |i| transaction("2", "out", counterpart: "Sortie #{i}") }
    transaction("100", "in", counterpart: "Don")
    get "/api/v1/administratio/transactions", params: { all: true }, headers: @auth
    assert_response :success
    assert_equal 56, body["transactions"].size
    assert_equal({ "count" => 56, "credit_cents" => 10_000, "debit_cents" => 11_000 }, body["totals"])
  end

  test "la recherche : contrepartie, note ou catégorie sans casse, avec le filtre de compte, jamais un autre hub" do
    a = transaction("5", "out", counterpart: "Brico Namur")
    b = transaction("6", "out", counterpart: "Autre", memo: "chez BRICO")
    c = transaction("7", "out", counterpart: "Divers", category: "Matériel brico")
    d = transaction("8", "out", counterpart: "Brico Banque", account: @bank)
    transaction("9", "out", counterpart: "Brico Ailleurs", account: CashAccount.cash_register_for(@other_hub))
    transaction("4", "out", counterpart: "Sans rapport")

    get "/api/v1/administratio/transactions", params: { q: "brico", all: true }, headers: @auth
    assert_equal [ a.id, b.id, c.id, d.id ].sort, body["transactions"].pluck("id").sort
    get "/api/v1/administratio/transactions", params: { q: "brico", cash_account_id: @bank.id, all: true }, headers: @auth
    assert_equal [ d.id ], body["transactions"].pluck("id")
  end

  test "le plafond de all=true se dit (capped)" do
    3.times { transaction("1", "in") }
    Api::V1::Administratio::TransactionsController.cap = 2
    get "/api/v1/administratio/transactions", params: { all: true }, headers: @auth
    assert_equal [ 2, true, 2 ], [ body["cap"], body["capped"], body["transactions"].size ]
    assert_equal 3, body.dig("totals", "count")
  ensure
    Api::V1::Administratio::TransactionsController.cap = Api::V1::Administratio::TransactionsController::CAP
  end

  test "la pagination d'avant tient : limit et offset, sans cap" do
    3.times { |i| transaction("1", "in", date: Date.new(2026, 1, 1 + i)) }
    get "/api/v1/administratio/transactions", params: { limit: 2, offset: 2 }, headers: @auth
    assert_equal 1, body["transactions"].size
    assert_nil body["cap"]
  end

  test "l'OpenAPI décrit la liste, la cellule et le gel" do
    get "/api/v1/openapi.json"
    paths = response.parsed_body["paths"]
    assert_match(/counts_by_tab/, paths.dig("/administratio/transactions", "get", "summary"))
    assert_match(/movement_frozen/, paths.dig("/administratio/transactions/{id}", "patch", "summary"))
    assert_match(/field_not_editable/, paths.dig("/administratio/transactions/{id}/field", "patch", "summary"))
  end

  test "la liste porte les comptes du hub : filtre, cellule de compte et saisie" do
    CashAccount.cash_register_for(@other_hub)
    get "/api/v1/administratio/transactions", headers: @auth
    expected = @hub.cash_accounts.ordered.map { |a| { "id" => a.id, "name" => a.name, "kind" => a.kind } }
    assert_equal expected, body["accounts"]
    assert_includes body["accounts"], { "id" => @bank.id, "name" => "Compte courant", "kind" => "bank" }
    assert body["accounts"].none? { _1["id"] == CashAccount.cash_register_for(@other_hub).id }, "rien d'un autre hub"
  end

  test "un mouvement rapproché garde date, montant et compte : on défait le rapprochement d'abord" do
    tx = transaction("5", "out")
    tx.reconcile_with!(expense)

    get "/api/v1/administratio/transactions/#{tx.id}", headers: @auth
    assert_equal [ "reconciled", %w[counterpart memo category] ], body["transaction"].values_at("frozen", "edit_fields")

    [ { amount_euros: "6" }, { date: "2026-04-01" }, { direction: "in" }, { cash_account_id: @bank.id } ].each do |change|
      patch "/api/v1/administratio/transactions/#{tx.id}", params: change, headers: @auth, as: :json
      assert_equal [ "movement_frozen", "reconciled" ], [ code, body.dig("error", "reason") ], change.inspect
    end
    %w[date cash_account_id credit debit].each do |frozen|
      cell(tx, frozen, frozen == "date" ? "2026-01-01" : "1")
      assert_equal [ "movement_frozen", [ frozen ] ], [ code, body.dig("error", "fields") ], frozen
    end
    assert_equal [ -500, Date.new(2026, 3, 10), @cash_register.id ], tx.reload.values_at(:amount_cents, :date, :cash_account_id)
    cell(tx, "memo", "Plants du verger")
    assert_response :success

    delete "/api/v1/administratio/transactions/#{tx.id}/reconcile", headers: @auth
    cell(tx, "debit", "6")
    assert_response :success
    assert_equal -600, tx.reload.amount_cents
  end

  test "un amount_cents négatif sans direction dit lui-même la sortie" do
    free = transaction("4", "in")
    patch "/api/v1/administratio/transactions/#{free.id}", params: { amount_cents: -300 }, headers: @auth, as: :json
    assert_response :success
    assert_equal -300, free.reload.amount_cents
    patch "/api/v1/administratio/transactions/#{free.id}", params: { amount_cents: 700 }, headers: @auth, as: :json
    assert_equal -700, free.reload.amount_cents, "un montant positif garde le sens existant"
  end
end
