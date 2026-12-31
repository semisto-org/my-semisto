require "test_helper"

# Administratio (finances) inc. 5 — le RAPPROCHEMENT : rattacher un mouvement du grand
# livre à une dépense/recette (correspondance par montant exact) + soldage automatique.
#
# La PAGE v1 redirige vers l'écran React (`react_redirects_test.rb`) : ses
# règles de lecture (propositions, écart, repli des vieilles pièces, TVA,
# écartés) vivent dans `api_administratio_reconciliation_rules_v1_test.rb` et
# `Rapprochement.test.tsx`. Restent ici les gestes (POST/DELETE) et le modèle.
class AdministratioReconciliationTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @cash_register = CashAccount.cash_register_for(@hub)
  end

  test "rapprocher lie le mouvement ET solde la dépense (payée)" do
    ex = @hub.expenses.create!(name: "Facture", amount_excl_vat_euros: "100", vat_rate: "0", payment_type: "bank_transfer", status: "processing", invoice_date: Date.current)
    tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "100", direction: "out")
    post reconcile_administratio_transaction_path(tx), params: { document_type: "Expense", document_id: ex.id }
    assert_response :redirect
    assert_equal "matched", tx.reload.status
    assert_equal ex, tx.reconciled_document
    assert_equal "paid", ex.reload.status
    assert_equal 0, @hub.transactions.to_reconcile.count
  end

  test "un mouvement crédit propose la recette de même montant et la solde (encaissée)" do
    rev = @hub.revenues.create!(name: "Subside", amount_excl_vat_euros: "500", vat_rate: "0", payment_method: "bank_transfer", status: "confirmed", date: Date.current)
    tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "500", direction: "in")
    assert_includes tx.reconciliation_candidates, rev
    post reconcile_administratio_transaction_path(tx), params: { document_type: "Revenue", document_id: rev.id }
    assert_equal "received", rev.reload.status
  end

  test "défaire un rapprochement" do
    ex = @hub.expenses.create!(name: "F", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "bank_transfer", status: "processing")
    tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "10", direction: "out")
    tx.reconcile_with!(ex)
    delete reconcile_administratio_transaction_path(tx)
    assert_response :redirect
    assert_nil tx.reload.reconciled_document_id
    assert_equal "unmatched", tx.status
  end

  test "on ne peut pas rapprocher une pièce déjà rapprochée ailleurs" do
    ex = @hub.expenses.create!(name: "F", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "bank_transfer", status: "processing")
    tx1 = @cash_register.transactions.create!(date: Date.current, amount_euros: "10", direction: "out")
    tx2 = @cash_register.transactions.create!(date: Date.current, amount_euros: "10", direction: "out")
    tx1.reconcile_with!(ex)
    post reconcile_administratio_transaction_path(tx2), params: { document_type: "Expense", document_id: ex.id }
    assert_nil tx2.reload.reconciled_document_id
  end

  test "les mouvements de caisse générés par une dépense cash ne sont pas à rapprocher" do
    @hub.expenses.create!(name: "Cash", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "cash", status: "paid")
    assert_equal 0, @hub.transactions.to_reconcile.count
  end

  test "écarter un mouvement le sort de la file et le range dans les écartés" do
    tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "3,50", direction: "out", counterpart: "Frais bancaires")
    assert_equal 1, @hub.transactions.to_reconcile.count
    post ignore_administratio_transaction_path(tx)
    assert_response :redirect
    assert_equal "ignored", tx.reload.status
    assert_equal 0, @hub.transactions.to_reconcile.count
    assert_equal 1, @hub.transactions.ignored_manual.count
  end

  test "remettre un mouvement écarté dans la file" do
    tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "3,50", direction: "out", status: "ignored")
    post restore_administratio_transaction_path(tx)
    assert_equal "unmatched", tx.reload.status
    assert_equal 1, @hub.transactions.to_reconcile.count
  end

  test "isolation hub : impossible de rapprocher avec la pièce d'un autre hub" do
    other_ex = hubs(:catalunya).expenses.create!(name: "Autre", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "bank_transfer")
    tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "10", direction: "out")
    post reconcile_administratio_transaction_path(tx), params: { document_type: "Expense", document_id: other_ex.id }
    assert_nil tx.reload.reconciled_document_id
  end

  # Créer la pièce depuis un mouvement puis revenir (page TVA) : un retour qui
  # sortirait de l'application (« //hote », « /\hote ») retombe sur la liste,
  # au lieu d'une 500 (OpenRedirectError) après la création et le rapprochement.
  test "créer une dépense depuis un mouvement : un retour hors de l'application retombe sur la liste" do
    [ "//evil.example", "/\\evil.example" ].each do |back|
      tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "40", direction: "out")
      post administratio_expenses_path, params: { reconcile_transaction_id: tx.id, return_to: back, expense: {
        name: "Plants", amount_excl_vat_euros: "40", vat_rate: "0", status: "processing", payment_type: "bank_transfer",
        expense_type: "merchandise", billing_zone: "belgium", invoice_date: Date.current
      } }
      assert_redirected_to administratio_expenses_path, back
      assert_equal "matched", tx.reload.status
    end
    tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "40", direction: "out")
    post administratio_expenses_path, params: { reconcile_transaction_id: tx.id, return_to: "/administratio/vat?quarter=2026-Q3", expense: {
      name: "Plants", amount_excl_vat_euros: "40", vat_rate: "0", status: "processing", payment_type: "bank_transfer",
      expense_type: "merchandise", billing_zone: "belgium", invoice_date: Date.current
    } }
    assert_redirected_to "/administratio/vat?quarter=2026-Q3"
  end

  test "créer une recette depuis un mouvement : un retour hors de l'application retombe sur la liste" do
    [ "//evil.example", "/\\evil.example" ].each do |back|
      tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "70", direction: "in")
      post administratio_revenues_path, params: { reconcile_transaction_id: tx.id, return_to: back, revenue: {
        name: "Subside", amount_excl_vat_euros: "70", vat_rate: "0", payment_method: "bank_transfer", status: "confirmed", date: Date.current
      } }
      assert_redirected_to administratio_revenues_path, back
      assert_equal "matched", tx.reload.status
    end
  end
end
