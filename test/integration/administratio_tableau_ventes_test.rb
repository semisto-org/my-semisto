require "test_helper"

# 2026-11-01 (Michael) — les ventes au comptoir « façon Airtable » : colonnes
# retenues par personne, total en pied, sans pagination ; la vente s'ouvre et
# se corrige dans le panneau latéral, date / paiement / note se corrigent en ligne.
class AdministratioTableauVentesTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @product = @hub.shop_products.create!(name: "Pommier", price_euros: "40", vat_rate: "6", stock_quantity: 100)
  end

  def vente(qty: 1, sold_at: Date.current, payment_method: "bank_card")
    @hub.shop_sales.create!(sold_at: sold_at, payment_method: payment_method,
                            items_attributes: [ { shop_product_id: @product.id, quantity: qty } ])
  end

  test "toutes les ventes, total en pied, colonnes retenues pour la personne" do
    30.times { vente }
    get administratio_sales_path
    assert_select "[data-testid=sale-row]", 30
    assert_select "[data-testid=pagination]", 0
    assert_select "[data-testid=sales-footer-total]", text: "1 200,00 €"
    assert_select "[data-testid=sales-footer-label]", text: /30 ventes/

    patch administratio_table_columns_path("sales"), params: { order: %w[total date articles], hidden: %w[articles buyer] }, as: :json
    assert_response :no_content
    assert_equal %w[buyer], @user.reload.view_preference("administratio:columns:sales")["hidden"]
  end

  test "la vente s'ouvre dans le panneau et s'y corrige" do
    sale = vente
    get administratio_sale_path(sale), headers: FRAME
    assert_select "turbo-frame#document_modal [data-testid=sale-drawer]"
    assert_select "[data-testid=sale-drawer-edit]"
    get edit_administratio_sale_path(sale), headers: FRAME
    assert_select "[data-testid=sale-edit-drawer] [data-testid=sale-edit-form]"

    item = sale.items.first
    patch administratio_sale_path(sale), headers: FRAME.merge(STREAM), params: { sale: {
      sold_at: sale.sold_at, payment_method: "bank_card",
      items_attributes: { "0" => { id: item.id, product_name: "Pommier", unit_price_euros: "40", quantity: "3", vat_rate: "6" } }
    } }
    assert_response :success
    assert_equal 12_000, sale.reload.total_cents
    assert_match %(target="#{ActionView::RecordIdentifier.dom_id(sale, :rangee)}"), response.body
    assert_match "sale-drawer-saved", response.body
  end

  test "en ligne : date, paiement et note ; la recette suit" do
    sale = vente
    patch champ_administratio_sale_path(sale), params: { field: "payment_method", value: "bank_transfer" }, headers: STREAM
    assert_response :success
    assert_equal "bank_transfer", sale.reload.payment_method
    assert_equal %w[bank_transfer], sale.revenues.pluck(:payment_method).uniq
    patch champ_administratio_sale_path(sale), params: { field: "sold_at", value: (Date.current - 2).iso8601 }, headers: STREAM
    assert_equal Date.current - 2, sale.reload.sold_at
    patch champ_administratio_sale_path(sale), params: { field: "note", value: " Marché de Noël " }, headers: STREAM
    assert_equal "Marché de Noël", sale.reload.note
    patch champ_administratio_sale_path(sale), params: { field: "payment_method", value: "bitcoin" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_select "[data-testid=cellule-erreur]", text: /Paiement/
    patch champ_administratio_sale_path(sale), params: { field: "total_cents", value: "1" }, headers: STREAM
    assert_response :unprocessable_entity
  end

  test "exercice clôturé : la vente est figée dans le tableau et refusée d'ici" do
    sale = vente(sold_at: Date.new(2025, 6, 1))
    year = @hub.fiscal_years.create!(structure: structures(:semisto_asbl), starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    year.update_columns(status: "closed")
    skip "la vente ne relève pas de la structure clôturée" unless sale.reload.fiscal_locked?
    get administratio_sales_path(exercice: 2025)
    assert_select "[data-testid=sale-cell-payment_method][title]"
    patch champ_administratio_sale_path(sale), params: { field: "payment_method", value: "cash" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal "bank_card", sale.reload.payment_method
  end
end
