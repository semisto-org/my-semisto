require "application_system_test_case"

# Administratio (finances) inc. 1 : grand livre (la caisse est en React). Rendu + capture PR.
class AdministratioFinancesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @caisse = CashAccount.caisse_for(@hub)
    @caisse.transactions.create!(date: Date.current, amount_euros: "250", direction: "in", counterpart: "Marché de Noël", memo: "Vente de plants", category: "Ventes")
    @caisse.transactions.create!(date: Date.current - 1, amount_euros: "42,50", direction: "out", counterpart: "Boulangerie Dupont", memo: "Pain pour l'atelier", category: "Alimentation")
    @caisse.transactions.create!(date: Date.current - 3, amount_euros: "80", direction: "out", counterpart: "Quincaillerie", memo: "Outils", category: "Matériel")
  end

  # 2026-12-10 : la page de la caisse est l'écran React (`Caisse.test.tsx` prouve la carte de solde, la saisie et les
  # mouvements ; `api_my_administratif_caisse_test.rb` la donnée). La saisie rapide du grand livre, qui partage le
  # formulaire `transactions/_form` et le geste `POST /transactions`, reste servie par la v1 et se prouve ici.
  test "enregistrer un mouvement depuis la saisie rapide du grand livre" do
    sign_in_as @user
    visit administratio_transactions_path
    find("[data-testid=ledger-quick-add] summary").click
    within "[data-testid=ledger-quick-add]" do
      select I18n.t("administratio.transactions.dir.in"), from: "transaction[direction]"
      fill_in "transaction[amount_euros]", with: "15"
      fill_in "transaction[counterpart]", with: "Adhésion Léa"
      click_button I18n.t("administratio.transactions.add")
    end
    assert_text "Adhésion Léa"
  end

  test "le grand livre liste les mouvements avec le compte" do
    sign_in_as @user
    visit administratio_transactions_path
    assert_selector "[data-testid=movements-table]"
    assert_text "Marché de Noël"
    assert_selector "[data-testid=administratio-tab-transactions][aria-current=page]"
    screenshot_responsive("administratio-transactions")
  end
end
