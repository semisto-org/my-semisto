require "test_helper"

# v2 (A7) : la Caisse d'Administratif (`GET /api/v1/my/administration/cash`),
# jumelle de l'écran v1 `/administratio/cash` : une caisse par structure, le
# solde sur toutes les dates, les mouvements de l'exercice, le verrou
# d'exercice, et les saisies lues strictement (`EnteredAmount`) par
# `/administratio/transactions`. Rien d'un autre hub.
class ApiMyAdministrationCashRegisterTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/cash".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 12, 10, 12) # les pièces du décor sont datées de 2026
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    @cash_register = CashAccount.cash_register_for(@hub, structure: @structure)
  end

  def transaction(euros, direction, date: Date.new(2026, 3, 10), cash_register: @cash_register, **attrs)
    cash_register.transactions.create!(date: date, amount_euros: euros, direction: direction, counterpart: "Exemple", **attrs)
  end

  def read(params = {})
    get URL, params: params
    assert_response :success
    response.parsed_body["administration_cash_register"]
  end

  def code = response.parsed_body.dig("error", "code")

  test "sans le grant administratio : 403" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
  end

  test "le solde au cent sur toutes les dates ; les mouvements et leurs totaux, ceux de l'exercice" do
    transaction("100,10", "in")
    transaction("0,20", "out")
    transaction("33,33", "out", date: Date.new(2025, 12, 31))
    transaction("1 000,01", "in", date: Date.new(2025, 1, 1))

    c = read(fiscal_year: 2026)
    assert_equal({ "id" => @cash_register.id, "name" => @cash_register.name, "structure_id" => @structure.id }, c["cash_register"])
    # 10 010 − 20 − 3 333 + 100 001 : la somme signée, exacte au cent.
    assert_equal({ "cents" => 106_658, "entries" => 110_011, "exits" => 3_353, "negatif" => false }, c["balance"])
    assert_equal({ "from" => "2026-01-01", "until" => "2026-12-31" }, c["period"])
    assert_equal({ "number" => 2, "entries" => 10_010, "exits" => 20, "net" => 9_990 }, c["totals"])
    assert_equal [ -20, 10_010 ].sort, c["rows"].map { _1["amount_cents"] }.sort
    assert_equal "caisse", c.dig("columns", "table")
    assert_not_includes c.dig("columns", "order"), "account"
    assert_equal "Entrée", c.dig("columns", "labels", "credit")
    assert_equal @structure.id, c.dig("context", "structure", "id"), "la barre montre la structure regardée"
    assert_includes c["ledger_url"], "cash_account_id=#{@cash_register.id}"

    assert_equal 4, read(fiscal_year: "all").dig("totals", "number"), "« tous » : toutes les dates"
  end

  test "un solde négatif est signalé, comme la v1" do
    transaction("5", "out")
    assert read.dig("balance", "negatif")
  end

  test "une caisse par structure, créée à la demande ; une structure d'un autre hub retombe sur la structure par défaut" do
    other = @hub.structures.create!(name: "Autre structure")
    transaction("5", "in")
    c = read(structure_id: other.id)
    assert_equal other.id, c.dig("cash_register", "structure_id")
    assert_not_equal @cash_register.id, c.dig("cash_register", "id")
    assert_equal [ 0, [] ], [ c.dig("balance", "cents"), c["rows"] ]

    foreign = hubs(:catalunya).structures.create!(name: "Ailleurs")
    c = read(structure_id: foreign.id)
    assert_equal @cash_register.id, c.dig("cash_register", "id")
    assert_equal 1, c["rows"].size
  end

  test "la caisse affichée est celle de la structure demandée : son solde, jamais celui de la caisse par défaut" do
    ygg = @hub.structures.create!(name: "Yggdrasil ASBL", vat_regime: "franchise", position: 1)
    transaction("11", "in")
    transaction("42", "in", cash_register: CashAccount.cash_register_for(@hub, structure: ygg))
    assert_equal 4_200, read(structure_id: ygg.id).dig("balance", "cents")
    assert_equal 1_100, read.dig("balance", "cents"), "sans structure demandée : celle du hub"
  end

  test "rien d'un autre hub : sa caisse ne compte pas dans la nôtre" do
    elsewhere = CashAccount.cash_register_for(hubs(:catalunya))
    transaction("7", "in", cash_register: elsewhere)
    transaction("3", "in")
    c = read(fiscal_year: 2026)
    assert_equal 300, c.dig("balance", "cents")
    assert_equal [ @cash_register.id ], c["rows"].map { _1["cash_account_id"] }.uniq
  end

  test "le verrou d'exercice : la ligne le dit, la saisie et la suppression sont refusées" do
    former = transaction("12", "out", date: Date.new(2025, 6, 1))
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31)).update_column(:status, "closed")

    c = read(fiscal_year: 2025)
    assert_equal [ { "from" => "2025-01-01", "until" => "2025-12-31", "label" => FiscalYear.last.label } ], c["closings"]
    row = c["rows"].sole
    assert row["fiscal_locked"]
    assert_not row["deletable"]
    assert_equal %w[memo], row["edit_fields"]

    post "/api/v1/administratio/transactions", params: { cash_account_id: @cash_register.id, date: "2025-03-01", direction: "in", amount_euros: "10" },
                                                headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code

    patch "/api/v1/administratio/transactions/#{former.id}/field", params: { field: "debit", value: "13" }, headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal 1_200, former.reload.amount_cents.abs
  end

  test "la saisie de la caisse : montant lu strictement, jamais arrondi ni mis à zéro" do
    post "/api/v1/administratio/transactions", params: { cash_account_id: @cash_register.id, date: "2026-03-01", direction: "out",
                                                        amount_euros: "1 234,56", counterpart: "Exemple" }, headers: SAME_ORIGIN, as: :json
    assert_response :created
    assert_equal(-123_456, response.parsed_body.dig("transaction", "amount_cents"))

    %w[12,345 abc 1.234].each do |unreadable|
      assert_no_difference -> { @cash_register.transactions.count } do
        post "/api/v1/administratio/transactions", params: { cash_account_id: @cash_register.id, date: "2026-03-01", direction: "in", amount_euros: unreadable },
                                                    headers: SAME_ORIGIN, as: :json
      end
      assert_response :unprocessable_content, unreadable
    end
  end

  test "la cellule Entrée ou Sortie : « 1 234,56 » se lit, « 12,345 » est refusé sans rien changer" do
    tx = transaction("10", "in")
    patch "/api/v1/administratio/transactions/#{tx.id}/field", params: { field: "debit", value: "1 234,56" }, headers: SAME_ORIGIN, as: :json
    assert_response :success
    assert_equal(-123_456, tx.reload.amount_cents)
    assert_equal(-123_456, response.parsed_body.dig("transaction", "amount_cents"))

    patch "/api/v1/administratio/transactions/#{tx.id}/field", params: { field: "credit", value: "12,345" }, headers: SAME_ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal(-123_456, tx.reload.amount_cents)
  end

  test "une ligne née d'une pièce payée en espèces garde date et montant, ne se supprime pas" do
    tx = transaction("8", "out", source: "cash_expense")
    row = read(fiscal_year: 2026)["rows"].sole
    assert_equal [ "cash_piece", false ], row.values_at("frozen", "deletable")
    assert_equal %w[counterpart memo category], row["edit_fields"]
    assert_equal tx.id, row["id"]
  end

  test "la ligne partagée garde les cellules figées de la v1" do
    assert_equal Administratio::TransactionsController::FROZEN_FIELDS, Administratio::TransactionRow::FROZEN_FIELDS
  end
end
