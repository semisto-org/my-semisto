require "test_helper"

# Audit comptable (priorité 6) — le budget annuel d'une structure : pré-rempli
# du réalisé de l'année d'avant, voté par l'AG (et figé), suivi contre le réalisé.
class BudgetTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @structure = structures(:semisto_asbl)
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0)
    @nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1)

    revenue = ->(ht, category, pole, date) do
      @hub.revenues.create!(name: "R #{category}", amount_excl_vat_euros: ht.to_s, vat_rate: "21", status: "received",
                            date: date, category: category, pole: pole, structure: @structure)
    end
    expense = ->(ht, category, poles, date, status: "paid") do
      @hub.expenses.create!(name: "D #{category}", amount_excl_vat_euros: ht.to_s, vat_rate: "21", status: status,
                            invoice_date: date, category: category, pole_ids: poles.map(&:id), structure: @structure)
    end
    # 2025 — l'année de référence du budget 2026.
    revenue.(12_000.40, "Formations", @academy, Date.new(2025, 3, 1))
    expense.(3_000, "Location de salle", [ @academy ], Date.new(2025, 4, 1))
    expense.(1_000, "Assurance", [ @academy, @nursery ], Date.new(2025, 5, 1))
    # 2026 — le réalisé suivi.
    revenue.(5_000, "formations ", @academy, Date.new(2026, 3, 1)) # casse et espaces : même catégorie
    expense.(4_000, "Location de salle", [ @academy ], Date.new(2026, 4, 1))
    expense.(700, "Imprévu", [ @nursery ], Date.new(2026, 5, 1))
    expense.(9_999, "Location de salle", [ @academy ], Date.new(2026, 11, 1), status: "planned") # pas réalisé
  end

  test "pré-rempli du réalisé de l'année d'avant, par pôle et catégorie, à l'euro" do
    budget = Budget.for(@structure, 2026).prefill!
    assert budget.persisted?
    rows = budget.lines.map { |l| [ l.kind, l.pole&.label, l.category, l.amount_cents ] }
    assert_includes rows, [ "revenue", "Academy", "Formations", 1_200_000 ]
    assert_includes rows, [ "expense", "Academy", "Location de salle", 300_000 ]
    assert_includes rows, [ "expense", "Academy", "Assurance", 50_000 ]          # ventilée à parts égales
    assert_includes rows, [ "expense", "Pépinière-école", "Assurance", 50_000 ]
    assert_equal 4, budget.lines.size
    assert_equal 1_200_000 - 400_000, budget.result_cents
  end

  test "budget contre réalisé : écarts, ligne « reste du pôle » et hors budget" do
    budget = Budget.for(@structure, 2026).prefill!
    comparison = budget.comparison(today: Date.new(2026, 7, 2))

    trainings = comparison.revenue_rows.find { |r| r.category == "Formations" }
    assert_equal 500_000, trainings.actual_cents
    assert_equal(-700_000, trainings.variance_cents)
    assert trainings.unfavorable?

    room = comparison.expense_rows.find { |r| r.category == "Location de salle" }
    assert_equal 400_000, room.actual_cents # la dépense prévue (planned) ne compte pas
    assert room.unfavorable?

    assert_equal [ "Imprévu" ], comparison.unbudgeted_rows.map(&:category)
    assert_in_delta 0.5, comparison.elapsed, 0.01

    # Une ligne sans catégorie prend le reste du pôle.
    budget.lines.create!(kind: "expense", pole: @nursery, amount_cents: 100_000)
    comparison = Budget.find(budget.id).comparison(today: Date.new(2026, 7, 2))
    assert_empty comparison.unbudgeted_rows
    remainder = comparison.expense_rows.find { |r| r.line && r.category.nil? }
    assert_equal 70_000, remainder.actual_cents
    assert_equal 500_000 - 470_000, comparison.actual_result_cents
  end

  test "approuvé par une AG de la structure, le budget se fige" do
    budget = Budget.for(@structure, 2026).prefill!
    ag = @hub.general_assemblies.create!(held_on: Date.new(2026, 3, 20), structure: @structure)
    budget.approve!(ag)

    line = budget.lines.first
    assert_not line.update(amount_cents: 1)
    assert_not line.destroy
    assert_not budget.destroy
    assert_raises(ActiveRecord::RecordInvalid) { budget.prefill! }
    assert_not budget.lines.build(kind: "revenue", amount_cents: 5).save
    assert_not ag.destroy

    budget.withdraw_approval!
    assert line.reload.update(amount_cents: 1)
  end

  test "l'AG d'une autre structure n'approuve pas, un budget par structure et par année" do
    other = @hub.structures.create!(name: "Yggdrasil")
    ag = @hub.general_assemblies.create!(held_on: Date.new(2026, 3, 20), structure: other)
    budget = Budget.for(@structure, 2026)
    budget.save!
    assert_raises(ActiveRecord::RecordInvalid) { budget.approve!(ag) }
    assert_not Budget.new(hub: @hub, structure: @structure, year: 2026).valid?
  end
end
