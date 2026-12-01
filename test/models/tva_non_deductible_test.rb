require "test_helper"

# Administratio — « TVA non déductible » (2026-10-21) : un achat sur simple ticket
# de caisse a bien supporté de la TVA, mais on ne la récupère pas. Ce n'est pas
# « Exonéré » : le TTC est le coût, rien ne va en grille 59. L'option n'existe
# que côté dépenses.
class TvaNonDeductibleTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @in_q = Date.new(2026, 5, 10)
    @quarter = VatReturn::Quarter.of(@in_q)
  end

  test "proposée aux dépenses et à leurs lignes, pas aux recettes" do
    assert_includes @hub.expense_vat_rate_options, "non_deductible"
    assert_not_includes @hub.vat_rate_options, "non_deductible"

    revenue = @hub.revenues.new(name: "Vente", amount_excl_vat_euros: "10", vat_rate: "non_deductible", status: "received", date: @in_q)
    assert_not revenue.valid?
    assert revenue.errors.of_kind?(:vat_rate, :inclusion)
  end

  test "saisie TVAC : le TTC du ticket devient le coût, TVA nulle" do
    ticket = @hub.expenses.create!(name: "Vis et chevilles", amount_euros: "24,20", vat_included: true,
                                   vat_rate: "non_deductible", status: "paid", invoice_date: @in_q)
    assert_equal 2_420, ticket.total_incl_vat_cents
    assert_equal 2_420, ticket.amount_excl_vat_cents
    assert_equal 0, ticket.vat_cents
  end

  test "déclaration : rien en 59, le coût en 82, ligne à part dans la ventilation" do
    before = VatReturn.new(@hub, @quarter)
    grid_59, grid_82 = before.grid_59, before.grid_82

    @hub.expenses.create!(name: "Ticket Brico", amount_euros: "121", vat_included: true,
                          vat_rate: "non_deductible", status: "paid", expense_type: "services_and_goods", invoice_date: @in_q)
    vat = VatReturn.new(@hub, @quarter)

    assert_equal grid_59, vat.grid_59
    assert_equal grid_82 + 12_100, vat.grid_82
    row = vat.rate_breakdown.find { |r| r[:rate] == "non_deductible" }
    assert_equal 12_100, row[:expenses_ht]
    assert_equal 0, row[:expenses_vat]
  end

  test "multi-taux : une ligne non déductible à côté d'une ligne à 21 %" do
    expense = @hub.expenses.create!(name: "Courses mixtes", status: "paid", invoice_date: @in_q, vat_rate: "21",
                                    lines_attributes: [
                                      { label: "Facture", amount_euros: "100", vat_rate: "21" },
                                      { label: "Ticket", amount_euros: "30", vat_rate: "non_deductible" }
                                    ])
    assert_equal Expense::MULTI_RATE, expense.vat_rate
    assert_equal 2_100, expense.vat_cents
    assert_equal 13_000 + 2_100, expense.total_incl_vat_cents
  end
end
