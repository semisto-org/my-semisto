require "test_helper"

# Administratio (finances) inc. 2 — les DÉPENSES : HT + TVA → TTC, statut, mode de
# paiement, et mouvement de caisse auto quand payée en espèces.
class AdministratioExpensesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "la liste des dépenses rend l'en-tête et les totaux" do
    get administratio_expenses_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.expenses.title")
    assert_select "[data-testid=expenses-totals]", false # résumé retiré le 2026-11-02 : le pied du tableau totalise
  end

  test "créer une dépense calcule la TVA et le TTC" do
    assert_difference -> { @hub.expenses.count }, 1 do
      post administratio_expenses_path, params: { expense: {
        name: "Terreau bio", supplier: "Jardinerie", amount_excl_vat_euros: "100", vat_rate: "6",
        payment_type: "bank_transfer", status: "processing", invoice_date: Date.current, expense_type: "services_and_goods", billing_zone: "belgium"
      } }
    end
    assert_response :redirect
    ex = @hub.expenses.order(:id).last
    assert_equal 10000, ex.amount_excl_vat_cents
    assert_equal 600, ex.vat_cents
    assert_equal 10600, ex.total_incl_vat_cents
  end

  test "un taux exonéré ne décompte pas de TVA" do
    post administratio_expenses_path, params: { expense: {
      name: "Assurance", amount_excl_vat_euros: "50", vat_rate: "exempt",
      payment_type: "bank_transfer", status: "processing", expense_type: "financial", billing_zone: "belgium"
    } }
    ex = @hub.expenses.order(:id).last
    assert_equal 0, ex.vat_cents
    assert_equal 5000, ex.total_incl_vat_cents
  end

  test "une dépense payée en espèces poste un mouvement de caisse (débit du TTC)" do
    caisse = CashAccount.caisse_for(@hub)
    post administratio_expenses_path, params: { expense: {
      name: "Pain atelier", supplier: "Boulangerie", amount_excl_vat_euros: "20", vat_rate: "6",
      payment_type: "cash", status: "paid", invoice_date: Date.current, expense_type: "services_and_goods", billing_zone: "belgium"
    } }
    ex = @hub.expenses.order(:id).last
    assert ex.cash_transaction_id.present?, "un mouvement de caisse doit être créé"
    assert_equal(-2120, ex.cash_transaction.amount_cents)
    assert_equal "cash_expense", ex.cash_transaction.source
    assert_equal(-2120, caisse.balance_cents)
  end

  test "repasser une dépense cash en virement retire le mouvement de caisse" do
    ex = @hub.expenses.create!(name: "X", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "cash", status: "paid")
    assert ex.cash_transaction_id.present?
    patch administratio_expense_path(ex), params: { expense: { payment_type: "bank_transfer" } }
    assert_response :redirect
    assert_nil ex.reload.cash_transaction_id
    assert_equal 0, CashAccount.caisse_for(@hub).balance_cents
  end

  test "filtrer par statut" do
    @hub.expenses.create!(name: "Payée", amount_excl_vat_euros: "10", vat_rate: "0", status: "paid", payment_type: "bank_transfer")
    @hub.expenses.create!(name: "En cours", amount_excl_vat_euros: "10", vat_rate: "0", status: "processing", payment_type: "bank_transfer")
    get administratio_expenses_path(status: "paid")
    assert_response :success
    assert_match "Payée", response.body
    assert_no_match "En cours", response.body
  end

  test "supprimer une dépense retire aussi son mouvement de caisse" do
    ex = @hub.expenses.create!(name: "Cash", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "cash", status: "paid")
    assert_equal(-1000, CashAccount.caisse_for(@hub).balance_cents)
    delete administratio_expense_path(ex), params: { deletion_reason: "Saisie en double" }
    assert_equal 0, CashAccount.caisse_for(@hub).transactions.count
  end

  # 2026-11-01 (Michael) : plus de pagination ; le pied de tableau totalise le filtre.
  test "la liste montre toutes les dépenses et le pied totalise le filtre" do
    105.times { |i| @hub.expenses.create!(name: "Dépense #{i}", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "bank_transfer", status: "processing") }
    @hub.expenses.create!(name: "Payée", amount_excl_vat_euros: "7", vat_rate: "0", payment_type: "bank_transfer", status: "paid")
    get administratio_expenses_path
    assert_response :success
    assert_select "[data-testid=pagination]", false
    assert_select "[data-testid=expense-row]", count: 106
    assert_select "tfoot [data-testid=expenses-footer-total_incl_vat]", text: /1\u00a0?\s?057,00/
    get administratio_expenses_path(status: "processing")
    assert_select "[data-testid=expense-row]", count: 105
    assert_select "tfoot [data-testid=expenses-footer-total_incl_vat]", text: /1\u00a0?\s?050,00/
  end

  test "isolation hub : dépense d'un autre hub → 404" do
    other = hubs(:catalunya).expenses.create!(name: "Autre", amount_excl_vat_euros: "1", vat_rate: "0", payment_type: "bank_transfer")
    get edit_administratio_expense_path(other)
    assert_response :not_found
  end
end
