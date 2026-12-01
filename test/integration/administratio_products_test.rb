require "test_helper"

# Comptoir (8.3b) — les PRODUITS : CRUD, grant, isolation hub.
class AdministratioProductsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "sans grant administratio → refus" do
    get administratio_products_path
    assert_redirected_to root_path
  end

  test "la liste des produits rend l'en-tête" do
    grant!
    get administratio_products_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.products.title")
  end

  test "créer un produit (prix TTC en euros → cents)" do
    grant!
    assert_difference -> { @hub.shop_products.count }, 1 do
      post administratio_products_path, params: { shop_product: {
        name: "Terreau 40 L", price_euros: "12,50", vat_rate: "6", stock_quantity: 20, stock_kind: "owned", active: "1"
      } }
    end
    product = @hub.shop_products.order(:id).last
    assert_equal 1250, product.price_cents
    assert_equal "6", product.vat_rate
  end

  test "modifier un produit" do
    grant!
    product = @hub.shop_products.create!(name: "X", price_euros: "5", vat_rate: "6")
    patch administratio_product_path(product), params: { shop_product: { name: "Y", price_euros: "9" } }
    assert_equal "Y", product.reload.name
    assert_equal 900, product.price_cents
  end

  test "isolation hub : produit d'un autre hub → 404" do
    grant!
    other = hubs(:catalunya).shop_products.create!(name: "Autre", price_euros: "1", vat_rate: "6")
    get edit_administratio_product_path(other)
    assert_response :not_found
  end

  private

  def grant! = InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
end
