require "test_helper"

# Administratif façon Stripe, PR 3 — le modèle de liste sur Dépenses : onglets qui
# comptent DANS les filtres, bascule « Sans justificatif », plage, vides.
class AdministratioListeDepensesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  def depense(nom, status: "processing", euros: 10)
    @hub.expenses.create!(name: nom, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status,
                          payment_type: "bank_transfer", invoice_date: Date.current)
  end

  test "les onglets comptent dans la recherche en cours et gardent les filtres" do
    depense("Terreau A", status: "ready_for_payment")
    depense("Terreau B", status: "paid")
    depense("Outils", status: "ready_for_payment")
    get administratio_expenses_path(q: "Terreau")
    assert_select "[data-testid=status-filter-tous]", text: /Tous\s*2/
    assert_select "[data-testid=status-filter-ready_for_payment]", text: /À payer\s*1/ do |a|
      assert_match "q=Terreau", a.first["href"]
    end
    assert_select "[data-testid=status-filter-tous][aria-current=page]"
  end

  test "la bascule « Sans justificatif » ne garde que les pièces sans document" do
    avec = depense("Avec pièce")
    avec.documents.attach(io: StringIO.new("%PDF-1.4"), filename: "f.pdf", content_type: "application/pdf")
    depense("Sans pièce")
    get administratio_expenses_path(justificatif: "manquant")
    assert_select "[data-testid=expense-row]", count: 1
    assert_select "[data-testid=expense-row]", text: /Sans pièce/
    assert_select "[data-testid=finance-sans-justificatif][aria-pressed=true]"
    assert_select "[data-testid=finance-filters-reset]"
  end

  # 2026-11-01 (Michael) : plus de pagination, le pied dit le nombre de pièces.
  test "le pied du tableau dit le nombre de pièces, sans pagination" do
    depense("Seule")
    get administratio_expenses_path
    assert_select "tfoot [data-testid=expenses-footer-label]", text: /1 pièce/
    101.times { |i| depense("Pièce #{i}") }
    get administratio_expenses_path
    assert_select "[data-testid=expense-row]", count: 102
    assert_select "tfoot [data-testid=expenses-footer-label]", text: /102 pièces/
  end

  test "un onglet vide le dit, un filtre vide propose de l'effacer" do
    depense("Payée", status: "paid")
    get administratio_expenses_path(status: "planned")
    assert_select "[data-testid=expenses-table]", false
    assert_match "Aucune dépense planifiée.", response.body
    get administratio_expenses_path(q: "introuvable")
    assert_select "[data-testid=liste-vide-filtres]"
  end

  test "la rangée s'ouvre en modale sur la fiche" do
    ex = depense("Cliquable")
    get administratio_expenses_path
    assert_select "tr[data-testid=expense-row][data-row-link-url-value=?][data-row-link-frame-value=document_modal]", administratio_expense_path(ex)
  end

  test "une structure sans dépense le dit, sans prétendre à un filtre" do
    @hub.expenses.create!(name: "Semisto", amount_excl_vat_euros: "10", vat_rate: "0", status: "paid",
                          payment_type: "bank_transfer", invoice_date: Date.current, structure: structures(:semisto_asbl))
    get administratio_expenses_path(structure_id: structures(:yggdrasil).id)
    assert_match "Aucune dépense pour #{structures(:yggdrasil).name}.", response.body
  end
end
