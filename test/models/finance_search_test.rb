require "test_helper"

# Administratio — scopes `search` et `for_period` des dépenses/recettes.
class FinanceSearchTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @contact = @hub.contacts.create!(first_name: "Odile", last_name: "Vanbelle", organisation_name: "Pépinières Wallonnes")
    @expense = @hub.expenses.create!(name: "Broyeur de branches", supplier: "Loxam", category: "Matériel",
                                     amount_excl_vat_euros: "120", vat_rate: "21", status: "paid",
                                     supplier_contact: @contact, invoice_date: Date.new(2026, 4, 2))
    @revenue = @hub.revenues.create!(name: "Stage greffage", category: "Formations", amount_excl_vat_euros: "300",
                                     vat_rate: "exempt", status: "received", contact: @contact, date: Date.new(2026, 4, 5))
  end

  test "recherche dépenses par objet, fournisseur texte et contact" do
    assert_includes Expense.search("broyeur"), @expense
    assert_includes Expense.search("loxam"), @expense
    assert_includes Expense.search("wallonnes"), @expense
    assert_empty @hub.expenses.search("introuvable-xyz")
  end

  test "recherche recettes par objet, catégorie et contact" do
    assert_includes Revenue.search("greffage"), @revenue
    assert_includes Revenue.search("formations"), @revenue
    assert_includes Revenue.search("odile"), @revenue
    assert_empty @hub.revenues.search("introuvable-xyz")
  end

  test "for_period filtre sur le trimestre (date de facture / date)" do
    t2 = VatReturn::Quarter.from_key("2026-T2").range
    t1 = VatReturn::Quarter.from_key("2026-T1").range
    assert_includes Expense.for_period(t2), @expense
    assert_not_includes Expense.for_period(t1), @expense
    assert_includes Revenue.for_period(t2), @revenue
    assert_not_includes Revenue.for_period(t1), @revenue
  end
end
