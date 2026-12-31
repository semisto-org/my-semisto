require "test_helper"

# Le volet de rapprochement in-situ (`transactions#reconcile_panel`) : le même volet que l'écran Rapprochement,
# chargé dans une page appelante, et le retour à cette page après le geste (`redirect_back`, `return_to`).
#
# Il était prouvé par deux bancs système qui l'ouvraient depuis la page TVA v1 (« rapprocher une transaction
# depuis la modale de la page TVA », « créer une dépense depuis la modale et revenir sur la TVA rapprochée »).
# La page TVA est celle de l'écran React (qui renvoie à l'écran Rapprochement) : le comportement du volet et
# du retour, lui, est ici, avec une page appelante donnée par l'en-tête Referer.
class AdministratioReconcilePanelTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    sign_in_as @user
    post switch_hub_path(@hub)
    @cash_register = CashAccount.cash_register_for(@hub)
    @day = Date.new(2026, 8, 1)
  end

  def caller_page(tx) = "/app/administration/vat?quarter=2026-T3&record=#{tx.id}"
  def referer(tx) = { "Referer" => "http://www.example.com#{caller_page(tx)}" }

  test "le volet propose la pièce de même TTC ; le geste la rapproche et revient à la page appelante" do
    expense = @hub.expenses.create!(name: "Terreau bio", supplier: "Delbard", amount_excl_vat_euros: "300", vat_rate: "21", status: "paid",
                                    expense_type: "merchandise", invoice_date: @day)
    tx = @cash_register.transactions.create!(date: @day, amount_cents: -36_300, counterpart: "Delbard", source: "manual", status: "unmatched", currency: "EUR")

    get reconcile_panel_administratio_transaction_path(tx), headers: referer(tx)
    assert_response :success
    assert_select "[data-testid=reconcile-modal] [data-testid=reconcile-suggestion]", minimum: 1
    assert_select "[data-testid=reconcile-modal] form[action=?]", reconcile_administratio_transaction_path(tx)
    assert_match "Terreau bio", response.body

    post reconcile_administratio_transaction_path(tx), params: { document_type: "Expense", document_id: expense.id }, headers: referer(tx)
    assert_redirected_to "http://www.example.com#{caller_page(tx)}"
    assert tx.reload.reconciled?
    assert_equal expense, tx.reconciled_document
  end

  test "créer la pièce depuis le volet : le formulaire part du mouvement, la création rapproche et revient à la page appelante" do
    tx = @cash_register.transactions.create!(date: @day, amount_cents: -12_100, counterpart: "Brico", memo: "Visserie serre",
                                      source: "manual", status: "unmatched", currency: "EUR")
    get reconcile_panel_administratio_transaction_path(tx), headers: referer(tx)
    create = css_select("[data-testid=reconcile-create-document]").first
    assert_not_nil create
    assert_includes create["href"], "from_transaction=#{tx.id}"
    assert_includes create["href"], CGI.escape(caller_page(tx)), "le retour est la page appelante"

    # Le formulaire est celui du tiroir React (préremplissage : `api_my_administration_from_transaction_test.rb`).
    # Un retour qui n'est pas le Rapprochement n'est pas repris : l'écran revient à son propre Rapprochement.
    get new_administratio_expense_path(from_transaction: tx.id, return_to: caller_page(tx))
    assert_redirected_to "/app/administration/expenses?from=#{tx.id}&record=new"

    post administratio_expenses_path, params: { reconcile_transaction_id: tx.id, return_to: caller_page(tx), expense: {
      name: "Visserie serre", amount_excl_vat_euros: "100", vat_rate: "21", status: "processing", payment_type: "bank_transfer",
      expense_type: "merchandise", billing_zone: "belgium", invoice_date: @day
    } }
    assert_redirected_to caller_page(tx)
    assert tx.reload.reconciled?
    assert_equal [ "Visserie serre", 12_100 ], [ tx.reconciled_document.name, tx.reconciled_document.total_incl_vat_cents ]
  end

  test "le volet d'un mouvement d'un autre hub est introuvable" do
    elsewhere = CashAccount.cash_register_for(hubs(:catalunya)).transactions.create!(date: @day, amount_cents: -100, counterpart: "Ailleurs",
                                                                           source: "manual", status: "unmatched", currency: "EUR")
    get reconcile_panel_administratio_transaction_path(elsewhere)
    assert_response :not_found
  end
end
