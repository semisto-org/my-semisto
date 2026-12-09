require "application_system_test_case"

# Comptoir (8.3b), rendu + captures PR (saisie de vente), desktop + mobile. Les listes de
# produits et de ventes sont en React (règles prouvées dans `api_my_administratif_comptoir_test.rb`).
class AdministratioComptoirTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @hub.shop_products.create!(name: "Pommier « Reinette »", price_euros: "18", vat_rate: "6", stock_quantity: 24)
    @hub.shop_products.create!(name: "Terreau forêt-jardin 40 L", price_euros: "12,50", vat_rate: "6", stock_quantity: 60)
    @hub.shop_products.create!(name: "Atelier greffe (place)", price_euros: "45", vat_rate: "21", stock_quantity: 8)
    @hub.shop_sales.create!(sold_at: Date.current - 1, payment_method: "cash", customer_label: "Marché de Yvoir",
      items_attributes: [ { shop_product_id: @hub.shop_products.first.id, quantity: 2 } ])
  end

  test "la saisie de vente rapide calcule le total live (capture)" do
    sign_in_as @user
    visit new_administratio_sale_path
    assert_selector "[data-testid=sale-form]"
    fill_in "sale[items_attributes][0][quantity]", with: "3"
    assert_selector "[data-testid=sale-total]", text: "€"
    screenshot_responsive("administratio-comptoir-vente")
  end
end
