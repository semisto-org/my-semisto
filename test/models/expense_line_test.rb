require "test_helper"

# Administratio — dépense multi-taux (lignes HT + taux) et TVA intracom explicite.
class ExpenseLineTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "une dépense avec lignes somme HT/TVA/TTC et passe en multi" do
    e = @hub.expenses.create!(name: "Facture mixte", status: "paid",
      lines_attributes: [
        { label: "Biens", amount_euros: "100", vat_rate: "6" },
        { label: "Services", amount_euros: "40", vat_rate: "21" }
      ])
    assert e.multi_rate?
    assert_equal 14_000, e.amount_excl_vat_cents
    assert_equal 600 + 840, e.vat_cents
    assert_equal 15_440, e.total_incl_vat_cents
  end

  test "la déclaration ventile une dépense multi-taux par taux" do
    quarter = VatReturn::Quarter.from_key("2026-T2")
    @hub.expenses.create!(name: "Facture mixte", status: "paid", invoice_date: Date.new(2026, 5, 10),
      lines_attributes: [
        { label: "Biens", amount_euros: "100", vat_rate: "6" },
        { label: "Services", amount_euros: "40", vat_rate: "21" }
      ])
    vat = VatReturn.new(@hub, quarter)
    rates = vat.rate_breakdown.index_by { |r| r[:rate] }
    assert_equal 10_000, rates["6"][:expenses_ht]
    assert_equal 4_000, rates["21"][:expenses_ht]
    assert_equal 1_440, vat.grid_59 # TVA déductible totale
  end

  test "TVA intracom : le taux saisi fait foi, jamais d'estimation" do
    quarter = VatReturn::Quarter.from_key("2026-T2")
    # Sans taux d'autoliquidation → rien d'autoliquidé, listée dans les contrôles.
    unchecked = @hub.expenses.create!(name: "Godets NL", amount_excl_vat_euros: "100", vat_rate: "intracom",
      status: "paid", billing_zone: "intra_eu", invoice_date: Date.new(2026, 5, 10))
    # Avec taux 6 % → grille 55 exacte, hors contrôles.
    explicit = @hub.expenses.create!(name: "Plants DK", amount_excl_vat_euros: "200", vat_rate: "intracom",
      status: "paid", billing_zone: "intra_eu", eu_vat_rate: "6", invoice_date: Date.new(2026, 5, 10))
    assert_equal 1_200, explicit.eu_vat_cents

    vat = VatReturn.new(@hub, quarter)
    assert_equal 1_200, vat.grid_55
    check = vat.completeness_checks.find { |c| c[:key] == :reverse_charge_to_verify }
    assert_equal [ unchecked.id ], check[:items].map(&:id)
  end

  # 2026-10-22 — zone Belgique : le taux à autoliquider sert au cocontractant
  # (travaux facturés sans TVA, mention « autoliquidation »).
  test "zone Belgique : autoliquidation du cocontractant sur une pièce sans TVA" do
    e = @hub.expenses.create!(name: "Travaux", amount_excl_vat_euros: "2000", vat_rate: "0",
      status: "paid", billing_zone: "belgium", eu_vat_rate: "21")
    assert_equal "21", e.eu_vat_rate
    assert_equal 42_000, e.eu_vat_cents
    assert_equal 200_000, e.total_incl_vat_cents
  end

  test "zone Belgique : pas d'autoliquidation sur une pièce qui porte déjà de la TVA" do
    e = @hub.expenses.build(name: "Local", amount_excl_vat_euros: "50", vat_rate: "21",
      status: "paid", billing_zone: "belgium", eu_vat_rate: "21")
    assert_not e.valid?
    assert e.errors.of_kind?(:eu_vat_rate, :domestic_reverse_charge_with_vat)
    e.eu_vat_rate = "0"
    assert e.valid?, e.errors.full_messages.to_sentence
  end
end
