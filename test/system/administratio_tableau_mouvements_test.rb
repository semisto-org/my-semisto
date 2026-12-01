require "application_system_test_case"

# 2026-11-01 (Michael) — le grand livre « façon Airtable » : un mouvement
# s'ouvre dans le panneau latéral et s'y corrige ; la rangée du tableau suit
# sans recharger la page.
class AdministratioTableauMouvementsSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "administratio", hub: @hub)
    @tx = CashAccount.caisse_for(@hub).transactions.create!(date: Date.current, direction: "out", amount_euros: "86,40",
                                                             counterpart: "Brico Namur", memo: "Piquets")
  end

  test "corriger un mouvement dans le panneau latéral met la rangée à jour" do
    sign_in_as @user
    visit administratio_transactions_path
    find("[data-testid=movement-open]").click
    assert_selector "[data-testid=movement-detail-modal][open]", wait: ATTENTE_SERVEUR
    within "[data-testid=movement-detail-modal]" do
      js_fill "transaction[memo]", "Piquets châtaignier"
      find("[data-testid=drawer-tx-submit]").click
      assert_selector "[data-testid=movement-detail-saved]", wait: ATTENTE_SERVEUR
    end
    within "##{ActionView::RecordIdentifier.dom_id(@tx, :rangee)}" do
      assert_text "Piquets châtaignier"
    end
    assert_equal "Piquets châtaignier", @tx.reload.memo
  end
end
