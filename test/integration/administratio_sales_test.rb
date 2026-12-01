require "test_helper"

# Comptoir (8.3b) — la SAISIE DE VENTE : produits + quantités → recette(s) + caisse.
class AdministratioSalesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @product = @hub.shop_products.create!(name: "Pommier", price_euros: "40", vat_rate: "6", stock_quantity: 10)
  end

  test "sans grant → refus" do
    InterfaceGrant.where(user: @user).delete_all
    get administratio_sales_path
    assert_redirected_to root_path
  end

  test "la liste des ventes rend l'en-tête et les totaux" do
    get administratio_sales_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.sales.title")
    assert_select "[data-testid=sales-totals]"
  end

  test "valider une vente cash crée la vente, sa recette et crédite la caisse une fois" do
    caisse = CashAccount.caisse_for(@hub)
    assert_difference -> { @hub.shop_sales.count }, 1 do
      post administratio_sales_path, params: { sale: {
        sold_at: Date.current, payment_method: "cash",
        items_attributes: { "0" => { shop_product_id: @product.id, quantity: "2" } }
      } }
    end
    sale = @hub.shop_sales.order(:id).last
    assert_equal 8_000, sale.total_cents # 2 × 40 € TTC
    assert_equal 1, sale.revenues.count
    assert_equal 1, caisse.transactions.count
    assert_equal 8_000, caisse.balance_cents
    assert_equal 8, @product.reload.stock_quantity
  end

  test "les lignes à quantité nulle sont ignorées" do
    other = @hub.shop_products.create!(name: "Terreau", price_euros: "10", vat_rate: "6", stock_quantity: 5)
    post administratio_sales_path, params: { sale: {
      sold_at: Date.current, payment_method: "cash",
      items_attributes: {
        "0" => { shop_product_id: @product.id, quantity: "1" },
        "1" => { shop_product_id: other.id, quantity: "0" }
      }
    } }
    sale = @hub.shop_sales.order(:id).last
    assert_equal 1, sale.items.count
    assert_equal 5, other.reload.stock_quantity # non décrémenté
  end

  test "supprimer une vente retire la recette et le mouvement de caisse" do
    sale = @hub.shop_sales.create!(sold_at: Date.current, payment_method: "cash",
      items_attributes: [ { shop_product_id: @product.id, quantity: "1" } ])
    assert_equal 4_000, CashAccount.caisse_for(@hub).balance_cents
    delete administratio_sale_path(sale)
    assert_equal 0, CashAccount.caisse_for(@hub).balance_cents
    assert_equal 0, Revenue.where(shop_sale_id: sale.id).count
  end

  # ── Fiche, correction et acheteur (Michael, 2026-10-21) ────────────────────

  def sale!(**attrs)
    @hub.shop_sales.create!({ sold_at: Date.current, payment_method: "cash",
      items_attributes: [ { shop_product_id: @product.id, quantity: "2" } ] }.merge(attrs))
  end

  test "la fiche montre les articles, la ventilation TVA, l'acheteur et la recette" do
    sale = sale!(customer_label: "Passant")
    get administratio_sale_path(sale)
    assert_response :success
    assert_select "[data-testid=sale-items]", text: /Pommier/
    assert_select "[data-testid=sale-breakdown]", text: /6 %/
    assert_select "[data-testid=sale-buyer-value] [data-testid=sale-buyer-comptoir-badge]", text: /Vente comptoir · Passant/
    assert_select "[data-testid=sale-revenues] a[href=?]", administratio_revenue_path(sale.revenues.sole)
    assert_select "[data-testid=sale-edit]"
  end

  test "la liste mène à la fiche de chaque vente" do
    sale = sale!
    get administratio_sales_path
    assert_select "[data-testid=sale-link][href=?]", administratio_sale_path(sale)
  end

  test "corriger une vente depuis l'écran : articles, TVA, contact" do
    sale = sale!
    item = sale.items.first
    contact = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Lambert")
    get edit_administratio_sale_path(sale)
    assert_response :success
    assert_select "[data-testid=sale-edit-form]"
    assert_select "template"

    patch administratio_sale_path(sale), params: { buyer: "contact", sale: {
      sold_at: Date.current, payment_method: "bank_card", contact_id: contact.id, customer_label: "ignoré",
      items_attributes: {
        "0" => { id: item.id, product_name: "Pommier", unit_price_euros: "40", quantity: "1", vat_rate: "21", _destroy: "0" },
        "1" => { shop_product_id: "", product_name: "Tuteur", unit_price_euros: "5,50", quantity: "2", vat_rate: "21", _destroy: "0" }
      }
    } }
    assert_redirected_to administratio_sale_path(sale)
    sale.reload
    assert_equal 5_100, sale.total_cents
    assert_equal contact, sale.contact
    assert_nil sale.customer_label
    revenue = sale.revenues.sole
    assert_equal "21", revenue.vat_rate
    assert_equal 5_100, revenue.total_incl_vat_cents
    assert_equal "bank_card", revenue.payment_method
    assert_equal contact, revenue.contact
    assert_equal 0, CashAccount.caisse_for(@hub).balance_cents, "plus en espèces : la caisse est rendue"
    assert_equal 9, @product.reload.stock_quantity
  end

  test "« vente comptoir » efface le contact" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Lambert")
    sale = sale!(contact: contact)
    patch administratio_sale_path(sale), params: { buyer: "comptoir", sale: { contact_id: contact.id, customer_label: "Passant" } }
    assert_nil sale.reload.contact_id
    assert_equal "Passant", sale.customer_label
  end

  test "une correction refusée réaffiche le formulaire avec l'erreur" do
    sale = sale!
    patch administratio_sale_path(sale), params: { sale: {
      items_attributes: { "0" => { id: sale.items.first.id, quantity: "0" } }
    } }
    assert_response :unprocessable_entity
    assert_select "[data-testid=sale-errors]"
    assert_equal 2, sale.items.first.reload.quantity
  end

  test "une vente d'un exercice clôturé : fiche sans « Modifier », correction renvoyée à la fiche" do
    sale = sale!
    sale.update_columns(sold_at: Date.new(2025, 6, 1))
    sale.revenues.update_all(date: Date.new(2025, 6, 1), received_at: Date.new(2025, 6, 1))
    @hub.fiscal_years.create!(structure: Structure.default_for(@hub), starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
      .update_columns(status: "closed")
    get administratio_sale_path(sale)
    assert_select "[data-testid=sale-locked]"
    assert_select "[data-testid=sale-edit]", count: 0
    get edit_administratio_sale_path(sale)
    assert_redirected_to administratio_sale_path(sale)
  end

  test "créer l'acheteur à la volée en fait une personne" do
    post administratio_contact_searches_path(kind: "person"), params: { label: "Anne Lambert" }, as: :json
    assert_response :created
    contact = @hub.contacts.order(:id).last
    assert contact.person?
    assert_equal [ "Anne", "Lambert" ], [ contact.first_name, contact.last_name ]
  end

  test "un acheteur lié se voit comme contact, avec son lien, sur la fiche et dans la liste" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Lambert")
    lie = sale!(contact: contact)
    sale!(customer_label: "Passant")

    get administratio_sale_path(lie)
    assert_select "[data-testid=sale-buyer-contact-badge][href=?]", contacto_contact_path(contact), text: /Anne LAMBERT/
    assert_select "[data-testid=sale-buyer-comptoir-badge]", count: 0

    get administratio_sales_path
    assert_select "[data-testid=sale-row] [data-testid=sale-buyer-contact-badge][href=?]", contacto_contact_path(contact), count: 1
    assert_select "[data-testid=sale-row] [data-testid=sale-buyer-comptoir-badge]", text: /Vente comptoir · Passant/, count: 1
  end
end
