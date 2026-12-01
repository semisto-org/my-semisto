require "test_helper"

# Arrondi TVA (2026-10-20) — un montant saisi TVA COMPRISE fait foi : la TVA se
# déduit du TTC, et 100,00 € TTC à 21 % reste 100,00 € (R-2026-0138 avait dû être
# coupée en deux lignes de 41,32 € HT pour y arriver).
class VatIncludedTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "VatSplit garde le TTC au cent, quel que soit le taux" do
    [ "21", "6", "12", "5.5" ].each do |rate|
      (1..20_000).step(7).each do |gross|
        ht, vat = VatSplit.from_gross(gross, rate)
        assert_equal gross, ht + vat, "#{gross} cents à #{rate} %"
      end
    end
    assert_equal [ 8_264, 1_736 ], VatSplit.from_gross(10_000, "21")
    assert_equal [ 10_000, 0 ], VatSplit.from_gross(10_000, "exempt")
    assert_equal 1_735, VatSplit.vat_from_net(8_264, "21") # le chemin HT, lui, donne 99,99 €
  end

  test "une recette saisie TVAC garde son TTC" do
    r = @hub.revenues.create!(name: "Formation", status: "received", date: Date.current,
      vat_rate: "21", vat_included: true, amount_euros: "100")
    assert_equal 10_000, r.total_incl_vat_cents
    assert_equal 8_264, r.amount_excl_vat_cents
    assert_equal 1_736, r.vat_cents
    assert_in_delta 100.0, r.amount_euros
  end

  test "le même montant saisi HT garde l'ancien calcul" do
    r = @hub.revenues.create!(name: "Formation", status: "received", date: Date.current,
      vat_rate: "21", amount_euros: "82,64")
    assert_not r.vat_included?
    assert_equal 9_999, r.total_incl_vat_cents
  end

  test "changer le taux d'une pièce TVAC garde le TTC et refait la TVA" do
    e = @hub.expenses.create!(name: "Graines", status: "paid", invoice_date: Date.current,
      vat_rate: "21", vat_included: true, amount_euros: "100")
    e.update!(vat_rate: "6")
    assert_equal 10_000, e.total_incl_vat_cents
    assert_equal 9_434, e.amount_excl_vat_cents
    assert_equal 566, e.vat_cents
  end

  test "une dépense mise à jour sans toucher au montant ne bouge pas" do
    e = @hub.expenses.create!(name: "Graines", status: "paid", invoice_date: Date.current,
      vat_rate: "21", vat_included: true, amount_euros: "100")
    e.update!(name: "Graines potagères")
    assert_equal [ 8_264, 1_736, 10_000 ], [ e.amount_excl_vat_cents, e.vat_cents, e.total_incl_vat_cents ]
  end

  test "l'ordre des paramètres ne change rien (montant avant le mode)" do
    e = @hub.expenses.new(name: "Outils", status: "paid", invoice_date: Date.current)
    e.assign_attributes(amount_euros: "100", vat_rate: "21", vat_included: "true")
    e.save!
    assert_equal 10_000, e.total_incl_vat_cents
  end

  test "saisir le HT repasse la pièce en HT" do
    e = @hub.expenses.create!(name: "Outils", status: "paid", invoice_date: Date.current,
      vat_rate: "21", vat_included: true, amount_euros: "100")
    e.update!(amount_excl_vat_euros: "50")
    assert_not e.vat_included?
    assert_equal 6_050, e.total_incl_vat_cents
  end

  test "lignes multi-taux saisies TVAC : chaque TTC de ligne fait foi" do
    r = @hub.revenues.create!(name: "Vente shop", status: "received", date: Date.current, vat_included: true,
      lines_attributes: [
        { label: "Produit", amount_euros: "50", vat_rate: "6" },
        { label: "Livraison", amount_euros: "10", vat_rate: "21" }
      ])
    assert r.multi_rate?
    assert_equal 6_000, r.total_incl_vat_cents
    assert_equal [ 4_717, 283 ], [ r.lines.first.amount_excl_vat_cents, r.lines.first.vat_cents ]
    assert_in_delta 50.0, r.lines.first.amount_euros
    r.lines.first.update!(vat_rate: "21") # TTC de ligne gardé, TVA refaite
    assert_equal 5_000, r.lines.first.amount_excl_vat_cents + r.lines.first.vat_cents
  end

  test "les pièces existantes ne sont pas recalculées" do
    e = @hub.expenses.create!(name: "Ancienne", status: "paid", invoice_date: Date.current,
      vat_rate: "21", amount_excl_vat_euros: "82,64")
    e.update!(name: "Ancienne pièce")
    assert_equal 9_999, e.reload.total_incl_vat_cents
  end
end
