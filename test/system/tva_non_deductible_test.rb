require "application_system_test_case"

# Administratio — « TVA non déductible » (2026-10-21) : un achat sur simple ticket
# de caisse se saisit TVAC ; l'aperçu ne compte aucune TVA, le TTC est le coût, et
# la page TVA le range à part, sans rien en grille 59.
class TvaNonDeductibleSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  test "un ticket de caisse saisi en TVA non déductible" do
    sign_in_as @user
    visit new_administratio_expense_path
    fill_in "expense[name]", with: "Vis et chevilles (ticket Brico)"
    find("[data-testid=expense-vat-mode-ttc]", visible: :all).find(:xpath, "..").click
    find("[data-testid=expense-ht]").fill_in(with: "24,20")
    find("[data-testid=expense-vat]").select("TVA non déductible")
    within("[data-testid=expense-computed]") do
      assert_selector "[data-finance-amount-target=vat]", text: "0,00"
      assert_selector "[data-finance-amount-target=ttc]", text: "24,20"
      assert_selector "[data-finance-amount-target=htOut]", text: "24,20"
    end
    screenshot_responsive("tva-non-deductible-formulaire")

    find("[data-testid=expense-submit]").click
    assert_text "Vis et chevilles (ticket Brico)"
    expense = @hub.expenses.find_by!(name: "Vis et chevilles (ticket Brico)")
    assert_equal "non_deductible", expense.vat_rate
    assert_equal 2_420, expense.amount_excl_vat_cents
    assert_equal 0, expense.vat_cents

    visit administratio_expenses_path
    assert_selector "[data-testid=expense-vat-cell]", text: "TVA non déductible"
    screenshot_responsive("tva-non-deductible-liste")

    visit administratio_tva_path(quarter: VatReturn::Quarter.of(expense.invoice_date).key)
    within("[data-testid=tva-breakdown]") { assert_text "TVA non déductible" }
    screenshot_fullpage("tva-non-deductible-page-tva")
  end
end
