require "test_helper"

# Administratio — ventilation d'une dépense sur plusieurs projets (montants HT).
class ExpenseAllocationTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @p1 = Project.create!(hub: @hub, name: "Jardin-forêt communal", kind: "circle", creator: @user)
    @p2 = Project.create!(hub: @hub, name: "Cursus 2026", kind: "academy", creator: @user)
    @expense = @hub.expenses.create!(name: "Semences", amount_excl_vat_euros: "100", vat_rate: "6", status: "paid")
  end

  test "une dépense se ventile sur plusieurs projets avec des montants différents" do
    @expense.update!(allocations_attributes: [
      { project_id: @p1.id, amount_euros: "60" },
      { project_id: @p2.id, amount_euros: "40", note: "part formation" }
    ])
    assert_equal 2, @expense.allocations.count
    assert_equal 6_000, @expense.allocations.find_by(project: @p1).amount_cents
    assert_equal "part formation", @expense.allocations.find_by(project: @p2).note
    assert_equal @p1.id, @expense.reload.project_id # miroir = 1re ventilation
  end

  test "la somme des ventilations ne peut pas dépasser le HT" do
    @expense.assign_attributes(allocations_attributes: [
      { project_id: @p1.id, amount_euros: "80" },
      { project_id: @p2.id, amount_euros: "30" }
    ])
    assert_not @expense.valid?
    assert_match(/dépasse le montant HT/, @expense.errors.full_messages.join)
  end

  test "project_id posé sans ventilation (API/importeur) crée la ventilation auto à 100 %" do
    e = @hub.expenses.create!(name: "Godets", amount_excl_vat_euros: "50", vat_rate: "21",
                              status: "paid", project_id: @p2.id)
    assert_equal 1, e.allocations.count
    assert_equal 5_000, e.allocations.first.amount_cents
    assert_equal @p2, e.allocations.first.project
  end

  test "retirer toutes les ventilations vide le miroir project_id" do
    @expense.update!(allocations_attributes: [ { project_id: @p1.id, amount_euros: "100" } ])
    alloc = @expense.allocations.first
    @expense.update!(allocations_attributes: [ { id: alloc.id, _destroy: "1" } ])
    assert_equal 0, @expense.reload.allocations.count
    assert_nil @expense.project_id
  end

  test "pas de ventilation vers un projet d'un autre hub" do
    foreign = Project.create!(hub: hubs(:catalunya), name: "Autre hub", kind: "circle", creator: @user)
    alloc = @expense.allocations.new(project: foreign, amount_cents: 100)
    assert_not alloc.valid?
  end

  test "le bilan Academio compte le montant AFFECTÉ, pas la dépense entière" do
    @expense.update!(allocations_attributes: [
      { project_id: @p2.id, amount_euros: "40" }, { project_id: @p1.id, amount_euros: "60" }
    ])
    report = Academio::FinancialReport.new(@hub)
    row = report.rows.find { |r| r[:activity].id == @p2.id }
    assert_equal 4_000, row[:expenses_cents]
  end
end
