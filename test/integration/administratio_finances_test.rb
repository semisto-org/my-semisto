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
    get administratio_caisse_path
    assert_redirected_to root_path
  end

  test "la racine atterrit sur l'accueil, refait en v2" do
    get administratio_root_path
    assert_redirected_to "/app/administratif"
  end

  # 2026-12-10 : la PAGE de la caisse est l'écran React. Ses lectures (carte de solde, saisie rapide, titre) sont prouvées
  # par `Caisse.test.tsx` (« la carte de solde, les mouvements de l'exercice… », « la saisie… ») et par
  # `api_my_administratif_caisse_test.rb` ; les gestes (POST de `transactions`) restent servis et sont prouvés ci-dessous.
  test "la caisse mène à l'écran React, avec la structure du hub et l'exercice de la barre" do
    get administratio_caisse_path
    assert_redirected_to "/app/administratif/caisse?exercice=#{Date.current.year}&structure_id=#{Structure.default_for(@hub).id}"
  end

  test "enregistrer un mouvement de sortie décrémente le solde de la caisse" do
    caisse = CashAccount.caisse_for(@hub)
    assert_difference -> { caisse.transactions.count }, 1 do
      post administratio_transactions_path, params: { transaction: {
        cash_account_id: caisse.id, direction: "out", amount_euros: "40,00",
        date: Date.current, counterpart: "Boulangerie", memo: "pain", category: "Alimentation"
      } }
    end
    assert_response :redirect
    tx = caisse.transactions.order(:id).last
    assert_equal(-4000, tx.amount_cents)
    assert_equal "Boulangerie", tx.counterpart
    assert_equal(-4000, caisse.balance_cents)
  end

  test "un montant nul est refusé" do
    caisse = CashAccount.caisse_for(@hub)
    assert_no_difference -> { caisse.transactions.count } do
      post administratio_transactions_path, params: { transaction: {
        cash_account_id: caisse.id, direction: "in", amount_euros: "0", date: Date.current
      } }
    end
  end

  test "le grand livre liste les mouvements du hub" do
    caisse = CashAccount.caisse_for(@hub)
    caisse.transactions.create!(date: Date.current, amount_euros: "10", direction: "in", counterpart: "Don Alice")
    get administratio_transactions_path
    assert_response :success
    assert_select "[data-testid=movements-table]"
    assert_match "Don Alice", response.body
    assert_select "h1", text: I18n.t("administratio.transactions.title")
  end

  test "éditer un mouvement met à jour son montant et son sens" do
    caisse = CashAccount.caisse_for(@hub)
    tx = caisse.transactions.create!(date: Date.current, amount_euros: "50", direction: "out")
    assert_equal(-5000, tx.amount_cents)
    patch administratio_transaction_path(tx), params: { transaction: {
      direction: "in", amount_euros: "50", date: Date.current
    } }
    assert_response :redirect
    assert_equal 5000, tx.reload.amount_cents # sortie → entrée
  end

  test "supprimer un mouvement" do
    caisse = CashAccount.caisse_for(@hub)
    tx = caisse.transactions.create!(date: Date.current, amount_euros: "5", direction: "out")
    assert_difference -> { caisse.transactions.count }, -1 do
      delete administratio_transaction_path(tx), params: { deletion_reason: "Saisi sur le mauvais compte" }
    end
  end

  test "isolation hub : les mouvements d'un autre hub ne fuient pas" do
    other = hubs(:catalunya)
    other_caisse = CashAccount.caisse_for(other)
    other_caisse.transactions.create!(date: Date.current, amount_euros: "999", direction: "in", counterpart: "SECRET-CATALUNYA")
    get administratio_transactions_path
    assert_response :success
    assert_no_match "SECRET-CATALUNYA", response.body
  end

  test "isolation hub : éditer le mouvement d'un autre hub → 404" do
    other = hubs(:catalunya)
    other_tx = CashAccount.caisse_for(other).transactions.create!(date: Date.current, amount_euros: "1", direction: "in")
    get edit_administratio_transaction_path(other_tx)
    assert_response :not_found
  end
end
