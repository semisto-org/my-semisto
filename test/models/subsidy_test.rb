require "test_helper"

# Audit comptable (priorité 6, partie 2) — un subside : tranches reçues,
# dépenses justifiées, échéance du rapport, et ce que l'annexe doit dire.
class SubsidyTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @structure = structures(:semisto_asbl)
    @region = @hub.contacts.create!(kind: "organisation", organisation_name: "Région wallonne (essai)")
    @subsidy = @hub.subsidies.create!(structure: @structure, funder: @region, title: "Biodiversité 2026", status: "granted",
                                      granted_cents: 10_000_00, decided_on: Date.new(2026, 2, 1),
                                      period_starts_on: Date.new(2026, 1, 1), period_ends_on: Date.new(2026, 12, 31),
                                      report_due_on: Date.new(2027, 3, 31))
    tranche = ->(cents, status, date) do
      @hub.revenues.create!(name: "Tranche", amount_excl_vat_cents: cents, vat_rate: "exempt", legal_rubric: "subsides",
                            status: status, date: date, received_at: (date if status == "received"), structure: @structure)
    end
    @t1 = tranche.(6_000_00, "received", Date.new(2026, 3, 1))
    @t2 = tranche.(4_000_00, "confirmed", Date.new(2026, 12, 1))
    @depense = @hub.expenses.create!(name: "Plants", amount_excl_vat_cents: 2_500_00, vat_rate: "6", status: "paid",
                                     invoice_date: Date.new(2026, 4, 1), structure: @structure)
  end

  test "reçu, annoncé, à recevoir, justifié" do
    [ @t1, @t2, @depense ].each { |p| p.update!(subsidy: @subsidy) }
    @subsidy.reload
    assert_equal "Région wallonne (essai)", @subsidy.funder_name
    assert_equal 6_000_00, @subsidy.received_cents
    assert_equal 4_000_00, @subsidy.announced_cents
    assert_equal 4_000_00, @subsidy.to_receive_cents
    assert_equal 2_500_00, @subsidy.justified_cents
    assert_equal 7_500_00, @subsidy.to_justify_cents
  end

  test "l'échéance du rapport" do
    assert_equal :later, @subsidy.report_state(Date.new(2026, 10, 1))
    assert_equal :soon, @subsidy.report_state(Date.new(2027, 2, 15))
    assert_equal :late, @subsidy.report_state(Date.new(2027, 4, 1))
    @subsidy.update!(reported_on: Date.new(2027, 3, 20))
    assert_equal :done, @subsidy.report_state(Date.new(2027, 4, 1))
  end

  test "candidates : sans subside, de la structure, dans la période ; une autre structure refusée" do
    assert_includes @subsidy.candidate_revenues, @t1
    assert_includes @subsidy.candidate_expenses, @depense
    hors_periode = @hub.expenses.create!(name: "2025", amount_excl_vat_cents: 100, vat_rate: "21", status: "paid",
                                         invoice_date: Date.new(2025, 6, 1), structure: @structure)
    assert_not_includes @subsidy.candidate_expenses, hors_periode

    autre = @hub.structures.create!(name: "Yggdrasil")
    piece = @hub.expenses.create!(name: "Autre", amount_excl_vat_cents: 100, vat_rate: "21", status: "paid", structure: autre)
    assert_not piece.update(subsidy: @subsidy)
  end

  test "l'annexe : ce qui reste à recevoir à la clôture" do
    @t1.update!(subsidy: @subsidy)
    lignes = Subsidy.annex_lines(@structure, Date.new(2026, 12, 31))
    assert_equal 1, lignes.size
    assert_match "4 000,00 €", lignes.first
    @subsidy.update!(granted_cents: 6_000_00)
    assert_empty Subsidy.annex_lines(@structure, Date.new(2026, 12, 31))
  end

  test "supprimer le subside garde les pièces" do
    @t1.update!(subsidy: @subsidy)
    @subsidy.destroy!
    assert_nil @t1.reload.subsidy_id
  end
end
