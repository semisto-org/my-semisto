require "test_helper"

# 2026-11-01 (Michael) — les produits du comptoir « façon Airtable » : colonnes
# retenues par personne, stock et valeur en pied, sans pagination ; chaque
# cellule se corrige en ligne, le produit s'ouvre et se modifie dans le panneau.
class AdministratioProductTableTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  def product(name = "Pommier", price: "40", stock: 10)
    @hub.shop_products.create!(name: name, price_euros: price, vat_rate: "6", stock_quantity: stock)
  end

  # La liste (tous les produits, stock et valeur en pied) est en React : ses règles sont
  # prouvées dans `api_my_administration_counter_sale_test.rb`. Ici, le choix des colonnes, que
  # les deux écrans partagent.
  test "les colonnes d'un tableau se retiennent par personne" do
    patch administratio_table_columns_path("products"), params: { order: %w[price name], hidden: %w[name sku] }, as: :json
    assert_response :no_content
    assert_equal %w[sku], @user.reload.view_preference("administratio:columns:products")["hidden"]
  end

  test "le produit s'ouvre et se modifie dans le panneau" do
    product = self.product
    get edit_administratio_product_path(product), headers: FRAME
    assert_select "turbo-frame#document_modal [data-testid=product-drawer] [data-testid=product-form]"
    patch administratio_product_path(product), params: { shop_product: { name: "Pommier Reinette", price_euros: "42" } }, headers: FRAME.merge(STREAM)
    assert_response :success
    assert_equal 4200, product.reload.price_cents
    assert_match %(target="#{ActionView::RecordIdentifier.dom_id(product, :rangee)}"), response.body
    assert_match "product-drawer-saved", response.body

    patch administratio_product_path(product), params: { shop_product: { name: "" } }, headers: FRAME
    assert_response :unprocessable_entity
    assert_select "[data-testid=product-drawer] [data-testid=product-form]"
  end

  test "en ligne : chaque champ, avec ses refus" do
    product = self.product
    { "name" => [ " Pommier Boskoop ", :name, "Pommier Boskoop" ], "sku" => [ "POM-01", :sku, "POM-01" ],
      "price_euros" => [ "1 234,50 €", :price_cents, 123_450 ], "vat_rate" => [ "21", :vat_rate, "21" ],
      "stock_quantity" => [ "-2", :stock_quantity, -2 ], "stock_kind" => [ "consignment", :stock_kind, "consignment" ],
      "active" => [ "false", :active, false ] }.each do |field, (value, attr, expected)|
      patch champ_administratio_product_path(product), params: { field: field, value: value }, headers: STREAM
      assert_response :success, field
      assert_equal expected, product.reload.public_send(attr), field
    end
    patch champ_administratio_product_path(product), params: { field: "price_euros", value: "douze" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_select "[data-testid=cellule-erreur]", text: /Prix TTC/
    assert_equal 123_450, product.reload.price_cents
    patch champ_administratio_product_path(product), params: { field: "stock_quantity", value: "2,5" }, headers: STREAM
    assert_response :unprocessable_entity
    patch champ_administratio_product_path(product), params: { field: "name", value: "" }, headers: STREAM
    assert_response :unprocessable_entity
    patch champ_administratio_product_path(product), params: { field: "hub_id", value: "1" }, headers: STREAM
    assert_response :unprocessable_entity
  end
end
