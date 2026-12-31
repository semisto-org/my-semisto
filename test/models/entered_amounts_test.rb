require "test_helper"

# Relecture compta #79 : les lignes multi-taux et les ventilations lisent leurs
# montants comme la pièce (`EnteredAmounts`). « 1 234,56 » n'est plus enregistré
# à 0 €, et ce qui ne se lit pas refuse la pièce au lieu de valoir 0.
class EnteredAmountsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "Jardin-forêt communal", kind: "circle", creator: @user)
  end

  test "ExpenseLine#amount_euros= lit les milliers et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |input, cents|
      the_record = @hub.expenses.create!(name: "Facture mixte", status: "paid",
                                    lines_attributes: [ { label: "Biens", amount_euros: input, vat_rate: "6" } ])
      assert_equal cents, the_record.lines.first.amount_excl_vat_cents, input
      assert_equal cents, the_record.amount_excl_vat_cents, input
    end

    record = @hub.expenses.build(name: "Facture mixte", status: "paid",
                                lines_attributes: [ { label: "Biens", amount_euros: "abc", vat_rate: "6" } ])
    assert_not record.valid?
    assert record.lines.first.errors.added?(:amount_euros, :montant_illisible)
    assert_raises(ActiveRecord::RecordInvalid) { record.save! }
  end

  test "une ligne existante saisie illisible refuse la pièce entière (l'autosave la valide)" do
    record = @hub.expenses.create!(name: "Facture mixte", status: "paid",
                                  lines_attributes: [ { label: "Biens", amount_euros: "100", vat_rate: "6" } ])
    row = record.lines.first
    assert_not record.update(lines_attributes: [ { id: row.id, amount_euros: "1.234" } ])
    assert record.lines.first.errors.added?(:amount_euros, :montant_illisible)
    assert_equal 10_000, row.reload.amount_excl_vat_cents
  end

  test "ExpenseAllocation#amount_euros= lit les milliers et refuse l'illisible" do
    record = @hub.expenses.create!(name: "Semences", amount_excl_vat_euros: "20 000", vat_rate: "6", status: "paid")
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |input, cents|
      the_allocation = record.allocations.build(project: @project, amount_euros: input)
      assert the_allocation.valid?, the_allocation.errors.full_messages.to_sentence
      assert_equal cents, the_allocation.amount_cents, input
      record.allocations.delete(the_allocation)
    end

    allocation = record.allocations.build(project: @project, amount_euros: "abc")
    assert_not allocation.valid?
    assert allocation.errors.added?(:amount_euros, :montant_illisible)
    assert_not record.valid?
  end

  test "RevenueAllocation#amount_euros= lit les milliers et refuse l'illisible" do
    revenue = @hub.revenues.create!(name: "Facture design", amount_excl_vat_euros: "20000", vat_rate: "21",
                                    status: "draft", date: Date.current)
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |input, cents|
      the_allocation = revenue.allocations.build(project: @project, amount_euros: input)
      assert the_allocation.valid?, the_allocation.errors.full_messages.to_sentence
      assert_equal cents, the_allocation.amount_cents, input
      revenue.allocations.delete(the_allocation)
    end

    allocation = revenue.allocations.build(project: @project, amount_euros: "abc")
    assert_not allocation.valid?
    assert allocation.errors.added?(:amount_euros, :montant_illisible)
    assert_not revenue.valid?
  end

  test "une saisie corrigée efface l'erreur, une saisie vide vaut 0" do
    allocation = ExpenseAllocation.new(amount_euros: "abc")
    allocation.amount_euros = "12,50"
    allocation.valid?
    assert_not allocation.errors.added?(:amount_euros, :montant_illisible)
    assert_equal 1250, allocation.amount_cents
    allocation.amount_euros = ""
    assert_equal 0, allocation.amount_cents
  end
end
