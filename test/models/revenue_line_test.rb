require "test_helper"

# Administratio — recette multi-taux : les lignes (HT + taux) font foi.
class RevenueLineTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "une recette avec lignes somme HT/TVA/TTC et passe en multi" do
    r = @hub.revenues.create!(name: "Vente shop", status: "received", date: Date.current,
      lines_attributes: [
        { label: "Produit", amount_euros: "50", vat_rate: "6" },
        { label: "Livraison", amount_euros: "10", vat_rate: "21" }
      ])
    assert r.multi_rate?
    assert_equal 6_000, r.amount_excl_vat_cents
    assert_equal 300 + 210, r.vat_cents # 6 % de 50 € + 21 % de 10 €
    assert_equal 6_510, r.total_incl_vat_cents
  end

  test "retirer toutes les lignes revient au mono-taux" do
    r = @hub.revenues.create!(name: "Vente", status: "received", date: Date.current,
      lines_attributes: [ { label: "Produit", amount_euros: "50", vat_rate: "6" } ])
    assert r.multi_rate?
    r.update!(lines_attributes: [ { id: r.lines.first.id, _destroy: "1" } ], amount_excl_vat_euros: "50", vat_rate: "6")
    assert_not r.reload.multi_rate?
    assert_equal 5_000, r.amount_excl_vat_cents
    assert_equal 300, r.vat_cents
  end

  test "la déclaration TVA ventile une recette multi-taux dans les bonnes grilles" do
    quarter = VatReturn::Quarter.from_key("2026-T2")
    @hub.revenues.create!(name: "Vente shop", status: "received", date: Date.new(2026, 5, 10),
      lines_attributes: [
        { label: "Produit", amount_euros: "50", vat_rate: "6" },
        { label: "Livraison", amount_euros: "10", vat_rate: "21" }
      ])
    vat = VatReturn.new(@hub, quarter)
    assert_equal 5_000, vat.grid_01  # base 6 %
    assert_equal 1_000, vat.grid_03  # base 21 %
    assert_equal 510, vat.grid_54    # TVA totale
    rates = vat.rate_breakdown.index_by { |row| row[:rate] }
    assert_equal 5_000, rates["6"][:revenues_ht]
    assert_equal 1_000, rates["21"][:revenues_ht]
  end

  test "un taux de ligne hors config du hub est refusé" do
    r = @hub.revenues.new(name: "X", status: "received", date: Date.current,
      lines_attributes: [ { label: "Produit", amount_euros: "50", vat_rate: "99" } ])
    assert_not r.valid?
  end
end
