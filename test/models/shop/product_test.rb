require "test_helper"

# Comptoir (8.3b) — Shop::Product : prix TTC en cents, TVA validée contre la config du hub.
class Shop::ProductTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "prix TTC saisi en euros FR → cents" do
    product = @hub.shop_products.create!(name: "Terreau 40 L", price_euros: "12,50", vat_rate: "6")
    assert_equal 1250, product.price_cents
    assert_in_delta 12.5, product.price_euros, 0.001
  end

  test "le taux de TVA doit appartenir à la config du hub" do
    product = @hub.shop_products.new(name: "X", vat_rate: "17")
    assert_not product.valid?
    assert product.errors[:vat_rate].present?
  end

  test "les taux configurés du hub (6, 21, exempt) sont acceptés" do
    %w[6 21 exempt].each do |rate|
      assert @hub.shop_products.new(name: "P", vat_rate: rate).valid?, "taux #{rate} devrait être valide"
    end
  end

  test "hub requis au niveau modèle (scope_regime :hub)" do
    product = Shop::Product.new(name: "X", vat_rate: "6")
    assert_not product.valid?
    assert product.errors[:hub].present?
  end
end
