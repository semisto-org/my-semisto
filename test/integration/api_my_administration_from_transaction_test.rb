require "test_helper"

# v2 : « Créer la dépense / la recette depuis ce mouvement » du Rapprochement. Le tiroir React lit le
# formulaire prérempli (`from_transaction`), crée la pièce, puis la rapproche par l'API existante
# (`POST /administratio/transactions/:id/reconcile`). Ici : le préremplissage, et ses bornes (le
# mouvement d'un autre hub est ignoré, la lentille administratio est exigée, une pièce déjà
# enregistrée ou copiée ne se préremplit pas).
class ApiMyAdministrationFromTransactionTest < ActionDispatch::IntegrationTest
  EXPENSES = "/api/v1/my/administration/expenses/form".freeze
  REVENUES = "/api/v1/my/administration/revenues/form".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @account = CashAccount.cash_register_for(@hub)
    @output = @account.transactions.create!(date: Date.new(2026, 3, 10), amount_euros: "12,50", direction: "out", counterpart: "Pépinière Exemple", memo: "Plants de haie")
    @entry = @account.transactions.create!(date: Date.new(2026, 3, 12), amount_euros: "40", direction: "in", counterpart: "Ferme Exemple", memo: "Atelier greffe")
    @elsewhere = CashAccount.cash_register_for(hubs(:catalunya)).transactions.create!(date: Date.new(2026, 3, 11), amount_euros: "99", direction: "out", counterpart: "Ailleurs SARL")
  end

  def formulaire(url, **params)
    get url, params: params
    assert_response :success
    response.parsed_body["formulaire"]["valeurs"]
  end

  test "une dépense depuis un mouvement : libellé, fournisseur, date, payée par virement, montant TTC du mouvement" do
    v = formulaire(EXPENSES, from_transaction: @output.id)
    assert_nil v["id"]
    assert_equal "Plants de haie", v["name"]
    assert_equal "Pépinière Exemple", v["supplier"]
    assert_equal "paid", v["status"]
    assert_equal "bank_transfer", v["payment_type"]
    assert_equal "2026-03-10", v["invoice_date"]
    assert_equal "2026-03-10", v["payment_date"]
    assert_equal true, v["vat_included"]
    assert_match(/\A12[,.]50\z/, v["amount_euros"])
  end

  test "une recette depuis un mouvement : encaissée, TTC, à la date du mouvement" do
    v = formulaire(REVENUES, from_transaction: @entry.id)
    assert_nil v["id"]
    assert_equal "Atelier greffe", v["name"]
    assert_equal "received", v["status"]
    assert_equal true, v["vat_included"]
    assert_match(/\A40([,.]00)?\z/, v["amount_euros"])
  end

  test "le mouvement d'un autre hub est ignoré : le formulaire reste celui d'une pièce neuve, rien n'en fuit" do
    [ [ EXPENSES, "Ailleurs SARL" ], [ REVENUES, "Ailleurs SARL" ] ].each do |url, name|
      v = formulaire(url, from_transaction: @elsewhere.id)
      assert_equal "", v["name"]
      assert_not_includes response.body, name
      assert_not_equal "paid", v["status"] if url == EXPENSES
    end
    v = formulaire(EXPENSES, from_transaction: 0)
    assert_equal "", v["name"]
  end

  test "sans le grant administratio : 403, mouvement ou non" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get EXPENSES, params: { from_transaction: @output.id }
    assert_response :forbidden
    get REVENUES, params: { from_transaction: @entry.id }
    assert_response :forbidden
  end

  test "le préremplissage ne vaut que pour une pièce neuve : une copie garde sa source" do
    source = @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "10", vat_rate: "21", status: "processing", payment_type: "bank_transfer", invoice_date: Date.new(2026, 1, 5))
    v = formulaire(EXPENSES, dupliquer: source.id, from_transaction: @output.id)
    assert_not_equal "Plants de haie", v["name"]
  end

  test "un mouvement que l'écran ne rapprocherait pas est refusé sous un code nommé, jamais prérempli" do
    reconciled = @account.transactions.create!(date: Date.new(2026, 3, 13), amount_euros: "20", direction: "out", counterpart: "Déjà Payé")
    record = @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "20", vat_rate: "0", status: "paid", payment_type: "bank_transfer", invoice_date: Date.new(2026, 3, 13))
    reconciled.update_columns(reconciled_document_type: "Expense", reconciled_document_id: record.id)
    dismissed = @account.transactions.create!(date: Date.new(2026, 3, 14), amount_euros: "5", direction: "out", counterpart: "Frais", status: "ignored")
    species = @account.transactions.create!(date: Date.new(2026, 3, 15), amount_euros: "8", direction: "out", counterpart: "Espèces")
    species.update_columns(source: "cash_expense")

    get EXPENSES, params: { from_transaction: reconciled.id }
    assert_response :unprocessable_content
    assert_equal "movement_reconciled", response.parsed_body.dig("error", "code")
    get EXPENSES, params: { from_transaction: dismissed.id }
    assert_equal "movement_ignored", response.parsed_body.dig("error", "code")
    get EXPENSES, params: { from_transaction: species.id }
    assert_equal "cash_piece_movement", response.parsed_body.dig("error", "code")
    get EXPENSES, params: { from_transaction: @entry.id }
    assert_response :unprocessable_content
    assert_equal "direction_mismatch", response.parsed_body.dig("error", "code")
    get REVENUES, params: { from_transaction: @output.id }
    assert_response :unprocessable_content
    assert_equal "direction_mismatch", response.parsed_body.dig("error", "code")
    get REVENUES, params: { from_transaction: dismissed.id }
    assert_equal "movement_ignored", response.parsed_body.dig("error", "code")
    assert_not_includes response.body, "Déjà Payé"
  end

  test "l'OpenAPI documente from_transaction sur les deux formulaires" do
    get "/api/v1/openapi.json"
    paths = response.parsed_body["paths"]
    [ "/my/administration/expenses/form", "/my/administration/revenues/form" ].each do |path|
      names = paths.dig(path, "get", "parameters").map { _1["name"] }
      assert_includes names, "from_transaction", path
    end
  end
end
