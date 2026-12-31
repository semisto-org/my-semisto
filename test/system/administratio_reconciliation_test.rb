require "application_system_test_case"

# Administratio (finances) inc. 5 : la barre garde le badge « à rapprocher ». La page Rapprochement est celle de l'écran React (Playwright, Rapprochement.test.tsx).
class AdministratioReconciliationTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @cash_register = CashAccount.cash_register_for(@hub)
    # Deux pièces non réglées + deux mouvements bancaires de même montant.
    @hub.expenses.create!(name: "Honoraires comptable", supplier: "Fiduciaire Namur", amount_excl_vat_euros: "450", vat_rate: "0", status: "processing", payment_type: "bank_transfer", invoice_date: Date.current - 3)
    @hub.revenues.create!(name: "Subside Région wallonne", amount_excl_vat_euros: "5000", vat_rate: "0", status: "confirmed", payment_method: "bank_transfer", date: Date.current - 5)
    @cash_register.transactions.create!(date: Date.current, amount_euros: "450", direction: "out", counterpart: "Fiduciaire Namur", memo: "Virement honoraires")
    @cash_register.transactions.create!(date: Date.current, amount_euros: "5000", direction: "in", counterpart: "SPW", memo: "Subside")
  end

  test "le badge de la nav montre le nombre à rapprocher" do
    sign_in_as @user
    visit administratio_deadlines_path(ancienne: 1)
    assert_selector "[data-testid=reconcile-badge]", text: "2"
  end
end
