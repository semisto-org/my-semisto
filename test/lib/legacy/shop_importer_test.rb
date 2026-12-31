require "test_helper"

# Comptoir (8.3b) — Legacy::Shop::ProductImporter + SaleImporter. Lignes legacy
# SYNTHÉTIQUES inline (patron administratio_importer_test). Prouve : mapping prix TTC,
# stock NON re-décrémenté à l'import, génération recette+caisse, idempotence au rejeu,
# et le VERDICT double-comptage (chiffré) + garde-fou de liaison.
class LegacyShopImporterTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  def product_row(overrides = {})
    { id: 1, name: "Pommier Reinette", sku: "POM-01", description: "",
      unit_price: "40.00", vat_rate: "6", stock_kind: "owned", stock_quantity: 10,
      archived_at: nil, created_at: Time.utc(2024, 10, 1), updated_at: Time.utc(2024, 10, 1) }.merge(overrides)
  end

  def sale_row(overrides = {})
    { id: 1, sold_at: Date.new(2024, 10, 18), payment_method: "cash", customer_label: "Marché",
      notes: "", revenue_id: nil, contact_id: nil,
      created_at: Time.utc(2024, 10, 18), updated_at: Time.utc(2024, 10, 18),
      items: [ { id: 1, shop_sale_id: 1, shop_product_id: 1, quantity: 2, unit_price: "40.00", vat_rate: "6" } ] }.merge(overrides)
  end

  def import_products(rows) = Legacy::Shop::ProductImporter.new(hub: @hub).tap { |i| i.run(rows) }
  def import_sales(rows) = Legacy::Shop::SaleImporter.new(hub: @hub).tap { |i| i.run(rows) }

  test "importe les produits (prix TTC → cents, archived_at → inactif)" do
    import_products([
      product_row,
      product_row(id: 2, name: "Prestation", unit_price: "50.00", vat_rate: "21", stock_quantity: 5, archived_at: Time.utc(2025, 1, 1))
    ])
    assert_equal 2, @hub.shop_products.count
    p1 = LegacyRef.for("shop_products", 1).new_record
    assert_equal 4_000, p1.price_cents
    assert p1.active?
    p2 = LegacyRef.for("shop_products", 2).new_record
    assert_not p2.active?
  end

  test "vente cash : recette + caisse générées, stock NON re-décrémenté à l'import" do
    caisse = CashAccount.cash_register_for(@hub)
    import_products([ product_row ])
    import_sales([ sale_row ]) # 2 × 40 € = 80 € TTC, espèces

    sale = LegacyRef.for("shop_sales", 1).new_record
    assert_equal 8_000, sale.total_cents
    assert_equal Date.new(2024, 10, 18), sale.sold_at
    # Stock importé reflète déjà les ventes passées → inchangé (pas de re-décrément).
    assert_equal 10, LegacyRef.for("shop_products", 1).new_record.stock_quantity
    # Une recette comptoir + un mouvement de caisse, une seule fois.
    assert_equal 1, sale.revenues.count
    assert_equal 8_000, caisse.balance_cents
    assert_equal 1, caisse.transactions.count
    assert_equal "Ventes comptoir", sale.revenues.first.category
  end

  test "VERDICT double-comptage : ventes sans revenue_id → recettes créées sans doublon ; rejeu idempotent" do
    import_products([ product_row ])
    import_sales([ sale_row ])
    caisse = CashAccount.cash_register_for(@hub)

    # 1 vente → 1 recette comptoir, aucune recette préexistante (le legacy réel n'en avait pas).
    assert_equal 1, Revenue.where(hub: @hub).where.not(shop_sale_id: nil).count
    assert_equal 8_000, caisse.balance_cents

    # REJEU complet : zéro doublon (ni vente, ni recette, ni mouvement de caisse).
    import_products([ product_row ])
    import_sales([ sale_row ])
    assert_equal 1, @hub.shop_products.count
    assert_equal 1, @hub.shop_sales.count
    assert_equal 1, Revenue.where(hub: @hub).where.not(shop_sale_id: nil).count
    assert_equal 8_000, caisse.balance_cents
  end

  test "garde-fou : une vente avec revenue_id lie la recette importée au lieu d'en recréer une" do
    import_products([ product_row ])
    # Recette déjà importée par Administratio, mappée par LegacyRef.
    revenue = @hub.revenues.create!(name: "Vente legacy", amount_excl_vat_euros: "80", vat_rate: "0", status: "received", payment_method: "cash")
    LegacyRef.link!("revenues", 99, revenue)

    assert_no_difference -> { Revenue.count } do
      import_sales([ sale_row(id: 5, revenue_id: 99, items: [ { id: 9, shop_sale_id: 5, shop_product_id: 1, quantity: 2, unit_price: "40.00", vat_rate: "6" } ]) ])
    end
    sale = LegacyRef.for("shop_sales", 5).new_record
    assert_equal sale.id, revenue.reload.shop_sale_id, "la recette existante est liée à la vente"
    assert_equal [ revenue.id ], sale.revenues.pluck(:id), "la vente pointe la recette existante, aucune régénérée"
  end
end
