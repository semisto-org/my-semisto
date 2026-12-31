require "test_helper"

# Comptoir (8.3b) — Shop::Sale : snapshot des lignes, décrément de stock, et
# génération de la/les recette(s) + mouvement de caisse (UNE fois) via le
# bookkeeping existant des recettes.
class Shop::SaleTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @product = @hub.shop_products.create!(name: "Pommier Reinette", price_euros: "100", vat_rate: "6", stock_quantity: 10)
  end

  def build_sale(payment: "cash", qty: 2)
    @hub.shop_sales.create!(sold_at: Date.current, payment_method: payment,
      items_attributes: [ { shop_product_id: @product.id, quantity: qty } ])
  end

  test "la ligne fige le snapshot produit et calcule son total" do
    sale = build_sale(qty: 3)
    item = sale.items.first
    assert_equal "Pommier Reinette", item.product_name
    assert_equal 10_000, item.unit_price_cents # 100 € TTC
    assert_equal "6", item.vat_rate
    assert_equal 30_000, item.total_cents
    assert_equal 30_000, sale.total_cents
  end

  test "une vente décrémente le stock du produit" do
    assert_equal 10, @product.stock_quantity
    build_sale(qty: 4)
    assert_equal 6, @product.reload.stock_quantity
  end

  test "une vente cash génère UNE recette et crédite la caisse UNE fois" do
    cash_register = CashAccount.cash_register_for(@hub)
    sale = build_sale(payment: "cash", qty: 2) # 200 € TTC
    assert_equal 1, sale.revenues.count
    revenue = sale.revenues.first
    assert_equal "received", revenue.status
    assert_equal "6", revenue.vat_rate
    assert_equal 18_868, revenue.amount_excl_vat_cents # 20000 / 1.06 arrondi
    assert_equal 20_000, revenue.total_incl_vat_cents
    # Caisse créditée exactement une fois, du TTC.
    assert_equal 1, cash_register.transactions.count
    assert_equal 20_000, cash_register.balance_cents
    assert_equal revenue.cash_transaction_id, cash_register.transactions.first.id
  end

  test "une vente non-cash génère la recette mais ne touche pas la caisse" do
    cash_register = CashAccount.cash_register_for(@hub)
    sale = build_sale(payment: "bank_transfer", qty: 1)
    assert_equal 1, sale.revenues.count
    assert_nil sale.revenues.first.cash_transaction_id
    assert_equal 0, cash_register.balance_cents
  end

  test "une vente à taux de TVA mixtes génère une recette par taux" do
    other = @hub.shop_products.create!(name: "Prestation", price_euros: "50", vat_rate: "21", stock_quantity: 5)
    sale = @hub.shop_sales.create!(sold_at: Date.current, payment_method: "cash", items_attributes: [
      { shop_product_id: @product.id, quantity: 1 },
      { shop_product_id: other.id, quantity: 1 }
    ])
    assert_equal 2, sale.revenues.count
    assert_equal %w[21 6].sort, sale.revenues.pluck(:vat_rate).sort
  end

  test "supprimer une vente restaure le stock et retire recette + caisse" do
    cash_register = CashAccount.cash_register_for(@hub)
    sale = build_sale(payment: "cash", qty: 3) # stock 10 → 7
    assert_equal 7, @product.reload.stock_quantity
    assert_equal 1, Revenue.where(shop_sale_id: sale.id).count
    sale.destroy!
    assert_equal 10, @product.reload.stock_quantity
    assert_equal 0, Revenue.where(shop_sale_id: sale.id).count
    assert_equal 0, cash_register.balance_cents
  end

  test "une vente sans ligne est invalide" do
    sale = @hub.shop_sales.new(sold_at: Date.current, payment_method: "cash")
    assert_not sale.valid?
    assert sale.errors[:base].present?
  end

  # ── Correction d'une vente (Michael, 2026-10-21) ──────────────────────────

  test "corriger quantité et prix met à jour la recette en place, le stock et la caisse" do
    cash_register = CashAccount.cash_register_for(@hub)
    sale = build_sale(payment: "cash", qty: 2) # 200 € TTC, stock 8
    revenue = sale.revenues.sole
    number = revenue.piece_reference
    item = sale.items.first

    assert sale.update(items_attributes: [ { id: item.id, quantity: 3, unit_price_euros: "90,50", product_name: "Pommier (abîmé)" } ])

    assert_equal 27_150, sale.reload.total_cents
    assert_equal 7, @product.reload.stock_quantity # l'écart seulement (2 → 3)
    revenue.reload
    assert_equal revenue.id, sale.revenues.sole.id, "la recette est modifiée, pas recréée"
    assert_equal number, revenue.piece_reference
    assert_equal 27_150, revenue.total_incl_vat_cents
    assert_equal 25_613, revenue.amount_excl_vat_cents # 27150 / 1.06
    assert_includes revenue.name, "3× Pommier (abîmé)"
    assert_equal 27_150, cash_register.reload.balance_cents
    assert_equal 1, cash_register.transactions.count
    assert FinanceAuditEvent.for_record(revenue).where(action: "updated").exists?, "la correction est au journal"
  end

  test "changer le taux de TVA d'une ligne recalcule la TVA de la recette sans changer le TTC" do
    sale = build_sale(payment: "bank_card", qty: 1) # 100 € TTC à 6 %
    revenue = sale.revenues.sole
    assert sale.update(items_attributes: [ { id: sale.items.first.id, vat_rate: "21" } ])
    revenue.reload
    assert_equal "21", revenue.vat_rate
    assert_equal 10_000, revenue.total_incl_vat_cents
    assert_equal 8_264, revenue.amount_excl_vat_cents
    assert_equal 1_736, revenue.vat_cents
  end

  test "un taux qui n'est pas configuré sur le hub est refusé" do
    sale = build_sale(qty: 1)
    assert_not sale.update(items_attributes: [ { id: sale.items.first.id, vat_rate: "17" } ])
    assert_equal "6", sale.items.first.reload.vat_rate
  end

  test "ajouter une ligne à un autre taux crée sa recette ; la retirer la supprime avec motif" do
    sale = build_sale(payment: "cash", qty: 1)
    assert sale.update(items_attributes: [ { product_name: "Livraison", unit_price_euros: "12,10", quantity: 1, vat_rate: "21" } ])
    assert_equal %w[21 6], sale.revenues.pluck(:vat_rate).sort
    assert_equal 11_210, sale.reload.total_cents
    assert_equal 9, @product.reload.stock_quantity, "une ligne libre ne touche pas au stock"

    delivery = sale.items.find_by(product_name: "Livraison")
    revenue_21 = sale.revenues.find_by(vat_rate: "21")
    assert sale.update(items_attributes: [ { id: delivery.id, _destroy: "1" } ])
    assert_equal [ "6" ], sale.revenues.reload.pluck(:vat_rate)
    deleted = FinanceAuditEvent.for_record(revenue_21).find_by(action: "deleted")
    assert_equal Shop::Sale::UPDATE_REASON, deleted.reason
  end

  test "une vente liée à un contact le reporte sur sa recette" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Lambert")
    sale = @hub.shop_sales.create!(sold_at: Date.current, payment_method: "cash", contact: contact,
      items_attributes: [ { shop_product_id: @product.id, quantity: 1 } ])
    assert_equal contact, sale.revenues.sole.contact
    assert_equal "Anne LAMBERT", sale.buyer_name

    assert sale.update(contact: nil, customer_label: "Passant")
    assert_nil sale.revenues.sole.reload.contact_id
    assert_equal "Passant", sale.buyer_name
  end

  test "le contact d'un autre hub est refusé" do
    elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Pere", last_name: "Ailleurs")
    sale = build_sale(qty: 1)
    assert_not sale.update(contact: elsewhere)
  end

  test "le produit d'un autre hub est refusé sur une ligne ajoutée" do
    elsewhere = hubs(:catalunya).shop_products.create!(name: "Ailleurs", price_euros: "5", vat_rate: hubs(:catalunya).vat_rate_options.first, stock_quantity: 3)
    sale = build_sale(qty: 1)
    assert_not sale.update(items_attributes: [ { shop_product_id: elsewhere.id, quantity: 1 } ])
    assert_equal 3, elsewhere.reload.stock_quantity
  end

  test "une vente d'un exercice clôturé ne se corrige plus et ne se supprime plus" do
    sale = build_sale(qty: 1)
    sale.update_columns(sold_at: Date.new(2025, 6, 1))
    sale.revenues.update_all(date: Date.new(2025, 6, 1), received_at: Date.new(2025, 6, 1))
    year = @hub.fiscal_years.create!(structure: Structure.default_for(@hub), starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    year.update_columns(status: "closed")

    sale.reload
    assert sale.fiscal_locked?
    assert_not sale.update(customer_label: "Après coup")
    assert sale.errors.of_kind?(:base, :fiscal_year_closed)
    assert_not sale.destroy
    assert Shop::Sale.exists?(sale.id)
    assert_equal 9, @product.reload.stock_quantity, "le stock n'a pas bougé"
  end

  test "dater une vente dans un exercice clôturé est refusé" do
    sale = build_sale(qty: 1)
    year = @hub.fiscal_years.create!(structure: Structure.default_for(@hub), starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    year.update_columns(status: "closed")
    assert_not sale.update(sold_at: Date.new(2025, 6, 1))
    assert sale.errors.of_kind?(:base, :fiscal_year_closed)
  end

  test "une vente rapprochée garde son montant, mais ses infos restent libres" do
    sale = build_sale(payment: "bank_card", qty: 1)
    bank = @hub.cash_accounts.create!(name: "Triodos", kind: "bank", structure: Structure.default_for(@hub))
    bank.transactions.create!(date: Date.current, amount_euros: "100", direction: "in").reconcile_with!(sale.revenues.sole)

    assert sale.reload.reconciled?
    assert_not sale.update(items_attributes: [ { id: sale.items.first.id, quantity: 2 } ])
    assert_includes sale.errors[:base], I18n.t("administratio.sales.err_reconciled")
    assert_not sale.reload.update(payment_method: "cash")

    assert sale.reload.update(customer_label: "Marché de Noël", note: "Stand 4", sold_at: Date.current - 1)
    assert_equal Date.current - 1, sale.revenues.sole.reload.date
    assert_not sale.destroy, "une recette rapprochée ne part pas avec sa vente"
  end

  test "supprimer une vente journalise la suppression de sa recette avec un motif" do
    sale = build_sale(qty: 1)
    revenue = sale.revenues.sole
    assert sale.destroy
    deleted = FinanceAuditEvent.for_record(revenue).find_by(action: "deleted")
    assert_equal Shop::Sale::DELETION_REASON, deleted.reason
  end
end
