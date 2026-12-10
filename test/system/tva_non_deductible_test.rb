require "application_system_test_case"

# Administratio — « TVA non déductible » (2026-10-21) : un achat sur simple ticket
# de caisse se saisit TVAC ; l'aperçu ne compte aucune TVA, le TTC est le coût, et
# la TVA du trimestre le range à part, sans rien en grille 59. (La page TVA est celle de l'écran
# React : sa ventilation est lue par `api_my_administratif_tva_test.rb` et `Tva.test.tsx` ;
# ici, le calcul du trimestre lui-même, par le modèle.)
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

    vat = VatReturn.new(@hub, VatReturn::Quarter.of(expense.invoice_date), structure: expense.structure)
    ligne = vat.rate_breakdown.find { |r| r[:rate] == "non_deductible" }
    assert_operator ligne[:expenses_ht], :>=, 2_420
    assert_equal 0, ligne[:expenses_vat], "la TVA d'un ticket non déductible est nulle : elle ne va pas en grille 59"
  end
end
