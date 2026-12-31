require "test_helper"

# Administratio (finances) inc. 1 — la caisse + le grand livre (transactions).
# Grant-gated `administratio`, hub-scopé : caisse (compte cash) + mouvements signés.
class AdministratioFinancesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "sans grant administratio → accès refusé" do
    InterfaceGrant.where(user: @user, interface: "administratio", hub: @hub).delete_all
    get administratio_cash_register_path
    assert_redirected_to root_path
  end

  test "la racine atterrit sur l'accueil, refait en v2" do
    get administratio_root_path
    assert_redirected_to "/app/administration"
  end

  # 2026-12-10 : la PAGE de la caisse est l'écran React. Ses lectures (carte de solde, saisie rapide, titre) sont prouvées
  # par `Caisse.test.tsx` (« la carte de solde, les mouvements de l'exercice… », « la saisie… ») et par
  # `api_my_administration_cash_register_test.rb` ; les gestes (POST de `transactions`) restent servis et sont prouvés ci-dessous.
  test "la caisse mène à l'écran React, avec la structure du hub et l'exercice de la barre" do
    get administratio_cash_register_path
    assert_redirected_to "/app/administration/cash?fiscal_year=#{Date.current.year}&structure_id=#{Structure.default_for(@hub).id}"
  end

  test "enregistrer un mouvement de sortie décrémente le solde de la caisse" do
    cash_register = CashAccount.cash_register_for(@hub)
    assert_difference -> { cash_register.transactions.count }, 1 do
      post administratio_transactions_path, params: { transaction: {
        cash_account_id: cash_register.id, direction: "out", amount_euros: "40,00",
        date: Date.current, counterpart: "Boulangerie", memo: "pain", category: "Alimentation"
      } }
    end
    assert_response :redirect
    tx = cash_register.transactions.order(:id).last
    assert_equal(-4000, tx.amount_cents)
    assert_equal "Boulangerie", tx.counterpart
    assert_equal(-4000, cash_register.balance_cents)
  end

  test "un montant nul est refusé" do
    cash_register = CashAccount.cash_register_for(@hub)
    assert_no_difference -> { cash_register.transactions.count } do
      post administratio_transactions_path, params: { transaction: {
        cash_account_id: cash_register.id, direction: "in", amount_euros: "0", date: Date.current
      } }
    end
  end

  test "éditer un mouvement met à jour son montant et son sens" do
    cash_register = CashAccount.cash_register_for(@hub)
    tx = cash_register.transactions.create!(date: Date.current, amount_euros: "50", direction: "out")
    assert_equal(-5000, tx.amount_cents)
    patch administratio_transaction_path(tx), params: { transaction: {
      direction: "in", amount_euros: "50", date: Date.current
    } }
    assert_response :redirect
    assert_equal 5000, tx.reload.amount_cents # sortie → entrée
  end

  test "supprimer un mouvement" do
    cash_register = CashAccount.cash_register_for(@hub)
    tx = cash_register.transactions.create!(date: Date.current, amount_euros: "5", direction: "out")
    assert_difference -> { cash_register.transactions.count }, -1 do
      delete administratio_transaction_path(tx), params: { deletion_reason: "Saisi sur le mauvais compte" }
    end
  end

  test "isolation hub : éditer le mouvement d'un autre hub → 404" do
    other = hubs(:catalunya)
    other_tx = CashAccount.cash_register_for(other).transactions.create!(date: Date.current, amount_euros: "1", direction: "in")
    get edit_administratio_transaction_path(other_tx)
    assert_response :not_found
  end
end
