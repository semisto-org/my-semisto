require "test_helper"

# 2026-11-01 (Michael) — le grand livre (Mouvements) « façon Airtable », comme
# les Recettes et Dépenses (#1791) : colonnes retenues par personne, édition en
# ligne, entrées et sorties totalisées en pied, sans pagination, et le mouvement
# qui s'ouvre et se corrige dans le panneau latéral.
#
# La PAGE v1 redirige vers l'écran React ; ses règles de lecture (colonnes,
# pas de pagination, onglets, totaux, gel) vivent dans les tests d'API
# `api_administratio_transactions_test.rb` et `api_my_administration_transactions_test.rb`.
# Restent ici la cellule v1, le panneau (Turbo Frame) et l'isolation.
class AdministratioTransactionTableTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @cash_register = CashAccount.cash_register_for(@hub)
  end

  def transaction(**attrs)
    @cash_register.transactions.create!({ date: Date.current, amount_euros: "10", direction: "out", counterpart: "Fournisseur" }.merge(attrs))
  end

  def request_headers = css_select("[data-testid=movements-table] thead th[data-col]").map { _1["data-col"] }

  test "édition en ligne : contrepartie, catégorie, et le montant qui change de côté" do
    tx = transaction
    patch champ_administratio_transaction_path(tx), params: { field: "counterpart", value: " Brico Namur " }, headers: STREAM
    assert_response :success
    assert_equal "Brico Namur", tx.reload.counterpart
    assert_match "Brico Namur", response.body

    patch champ_administratio_transaction_path(tx), params: { field: "category", value: "Matériel" }, headers: STREAM
    assert_equal "Matériel", tx.reload.category

    patch champ_administratio_transaction_path(tx), params: { field: "credit", value: "12,50" }, headers: STREAM
    assert_equal 1250, tx.reload.amount_cents, "saisi dans Entrée : le mouvement devient une entrée"

    patch champ_administratio_transaction_path(tx), params: { field: "debit", value: "abc" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal 1250, tx.reload.amount_cents

    patch champ_administratio_transaction_path(tx), params: { field: "status", value: "ignored" }, headers: STREAM
    assert_response :unprocessable_entity
  end

  test "un mouvement venu de la banque garde sa date et son montant" do
    tx = transaction(bank_ref: "REF-1")
    patch champ_administratio_transaction_path(tx), params: { field: "debit", value: "99" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal(-1000, tx.reload.amount_cents)
    patch champ_administratio_transaction_path(tx), params: { field: "memo", value: "Facture 42" }, headers: STREAM
    assert_response :success
    assert_equal "Facture 42", tx.reload.memo
  end

  test "le mouvement s'ouvre et se corrige dans le panneau latéral" do
    tx = transaction(counterpart: "Ancien nom")
    get administratio_transaction_path(tx), headers: FRAME
    assert_response :success
    assert_select "turbo-frame#document_modal [data-testid=movement-detail-modal]"
    assert_select "[data-testid=movement-drawer-form] input[name=tiroir]"

    patch administratio_transaction_path(tx), params: { tiroir: "1", transaction: { counterpart: "Nouveau nom", memo: "Note", direction: "in", amount_euros: "20", date: Date.current } },
          headers: STREAM
    assert_response :success
    assert_equal [ "Nouveau nom", "Note", 2000 ], tx.reload.values_at(:counterpart, :memo, :amount_cents)
    assert_match "movement-detail-saved", response.body
    assert_match %(target="#{ActionView::RecordIdentifier.dom_id(tx, :rangee)}"), response.body

    # Sans le cadre : l'écran React ouvre la fiche dans son tiroir.
    get administratio_transaction_path(tx)
    assert_redirected_to "/app/administration/transactions?record=#{tx.id}"
  end

  test "isolation hub : le mouvement d'un autre hub ne s'ouvre ni ne s'édite" do
    other = CashAccount.cash_register_for(hubs(:catalunya)).transactions.create!(date: Date.current, amount_euros: "1", direction: "in")
    get administratio_transaction_path(other), headers: FRAME
    assert_response :not_found
    patch champ_administratio_transaction_path(other), params: { field: "memo", value: "x" }, headers: STREAM
    assert_response :not_found
  end
end
