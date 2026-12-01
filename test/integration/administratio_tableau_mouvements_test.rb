require "test_helper"

# 2026-11-01 (Michael) — le grand livre (Mouvements) « façon Airtable », comme
# les Recettes et Dépenses (#1791) : colonnes retenues par personne, édition en
# ligne, entrées et sorties totalisées en pied, sans pagination, et le mouvement
# qui s'ouvre et se corrige dans le panneau latéral.
class AdministratioTableauMouvementsTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @caisse = CashAccount.caisse_for(@hub)
  end

  def mouvement(**attrs)
    @caisse.transactions.create!({ date: Date.current, amount_euros: "10", direction: "out", counterpart: "Fournisseur" }.merge(attrs))
  end

  def entetes = css_select("[data-testid=movements-table] thead th[data-col]").map { _1["data-col"] }

  test "les colonnes se réordonnent et se masquent, retenues pour la personne" do
    mouvement
    get administratio_transactions_path
    assert_equal Administratio::TableColumns::TABLES["transactions"][:columns], entetes
    assert_select "style[data-table-columns-target=style]", text: /\[data-col="source"\]\{display:none\}/
    assert_select "[data-testid=table-head-credit]", text: "Entrée"

    ordre = %w[counterpart date] + (Administratio::TableColumns::TABLES["transactions"][:columns] - %w[counterpart date])
    patch administratio_table_columns_path("transactions"), params: { order: ordre, hidden: %w[memo counterpart] }, as: :json
    assert_response :no_content
    assert_equal %w[memo], @user.reload.view_preference("administratio:columns:transactions")["hidden"], "la contrepartie ne se masque pas"

    get administratio_transactions_path
    assert_equal ordre, entetes
    assert_equal %w[counterpart date], css_select("[data-testid=movement-row] td[data-col]").first(2).map { _1["data-col"] }
  end

  test "sans pagination : tous les mouvements, entrées et sorties totalisées en pied" do
    55.times { |i| mouvement(counterpart: "Sortie #{i}", amount_euros: "2") }
    mouvement(counterpart: "Don", direction: "in", amount_euros: "100")
    get administratio_transactions_path
    assert_select "[data-testid=movement-row]", 56
    assert_select "[data-testid=transactions-footer-credit]", text: /100,00/
    assert_select "[data-testid=transactions-footer-debit]", text: /110,00/
    assert_select "[data-testid=transactions-footer-label]", text: /56 mouvements/
  end

  test "les onglets suivent le rapprochement" do
    mouvement(counterpart: "Libre")
    mouvement(counterpart: "Frais bancaires", status: "ignored")
    get administratio_transactions_path(status: "ignored")
    assert_select "[data-testid=movement-row]", 1
    assert_select "[data-testid=status-filter-ignored]", text: /1/
    assert_select "[data-testid=status-filter-to_reconcile]", text: /1/
  end

  test "édition en ligne : contrepartie, catégorie, et le montant qui change de côté" do
    tx = mouvement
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
    tx = mouvement(bank_ref: "REF-1")
    patch champ_administratio_transaction_path(tx), params: { field: "debit", value: "99" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal(-1000, tx.reload.amount_cents)
    patch champ_administratio_transaction_path(tx), params: { field: "memo", value: "Facture 42" }, headers: STREAM
    assert_response :success
    assert_equal "Facture 42", tx.reload.memo

    get administratio_transactions_path
    assert_select "[data-testid=movement-cell-date][data-figee=true]"
  end

  test "le mouvement s'ouvre et se corrige dans le panneau latéral" do
    tx = mouvement(counterpart: "Ancien nom")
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

    # Sans le cadre : la page d'édition complète.
    get administratio_transaction_path(tx)
    assert_redirected_to edit_administratio_transaction_path(tx)
  end

  test "isolation hub : le mouvement d'un autre hub ne s'ouvre ni ne s'édite" do
    autre = CashAccount.caisse_for(hubs(:catalunya)).transactions.create!(date: Date.current, amount_euros: "1", direction: "in")
    get administratio_transaction_path(autre), headers: FRAME
    assert_response :not_found
    patch champ_administratio_transaction_path(autre), params: { field: "memo", value: "x" }, headers: STREAM
    assert_response :not_found
  end
end
