require "test_helper"

# ISC-439 — la commande de pépinière par l'API : création avec lignes, machine
# d'états LÉGALE (les transitions passent par le modèle), réservation de stock
# non silencieuse.
class ApiNurserioOrdersTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "nurserio") { |g| g.granted_by = @user }
    @token = ApiToken.create!(user: @user, hub: @hub, name: "cli", scopes: %w[projecto nurserio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @site = Nursery::Site.create!(hub: @hub, name: "Pépinière Yvoir")
    @container = Nursery::Container.create!(hub: @hub, name: "C3L")
    species = Plant::Species.first || Plant::Species.create!(latin_name: "Asimina triloba")
    variety = Plant::Variety.create!(species: species, latin_name: "Asimina triloba 'CLI'")
    @batch = Nursery::StockBatch.create!(hub: @hub, site: @site, container: @container,
                                         species: species, variety: variety, quantity: 10, available_quantity: 10,
                                         price_cents: 700, status: "available")
  end

  test "création avec lignes, process réserve, ready, pickup consomme" do
    post "/api/v1/nurserio/orders",
         params: { customer_name: "Client CLI", customer_email: "c@exemple.org", pickup_site_id: @site.id,
                   lines: [ { stock_batch_id: @batch.id, quantity: 3 } ] },
         headers: @auth, as: :json
    assert_response :created
    order = JSON.parse(response.body)["order"]
    assert_equal "new", order["status"]
    assert_equal 3, order["lines"].first["quantity"]
    id = order["id"]

    post "/api/v1/nurserio/orders/#{id}/process", headers: @auth
    assert_response :success
    out = JSON.parse(response.body)
    assert out["fully_reserved"]
    assert_equal 7, @batch.reload.available_quantity

    post "/api/v1/nurserio/orders/#{id}/ready", headers: @auth
    assert_response :success
    post "/api/v1/nurserio/orders/#{id}/pickup", headers: @auth
    assert_equal "picked_up", JSON.parse(response.body)["order"]["status"]
  end

  test "la réservation partielle est NON silencieuse" do
    post "/api/v1/nurserio/orders",
         params: { customer_name: "Gourmand", customer_email: "g@exemple.org", lines: [ { stock_batch_id: @batch.id, quantity: 25 } ] },
         headers: @auth, as: :json
    id = JSON.parse(response.body)["order"]["id"]
    post "/api/v1/nurserio/orders/#{id}/process", headers: @auth
    out = JSON.parse(response.body)
    assert_not out["fully_reserved"]
    assert_equal 1, out["unservable_lines"].size
  end

  test "une transition illégale est refusée par le modèle, pas maquillée" do
    post "/api/v1/nurserio/orders",
         params: { customer_name: "X", customer_email: "x@exemple.org", lines: [ { stock_batch_id: @batch.id, quantity: 1 } ] },
         headers: @auth, as: :json
    id = JSON.parse(response.body)["order"]["id"]
    post "/api/v1/nurserio/orders/#{id}/pickup", headers: @auth
    assert_response :unprocessable_content
  end

  test "cancel libère le stock réservé" do
    post "/api/v1/nurserio/orders",
         params: { customer_name: "X", customer_email: "x@exemple.org", lines: [ { stock_batch_id: @batch.id, quantity: 4 } ] },
         headers: @auth, as: :json
    id = JSON.parse(response.body)["order"]["id"]
    post "/api/v1/nurserio/orders/#{id}/process", headers: @auth
    assert_equal 6, @batch.reload.available_quantity
    post "/api/v1/nurserio/orders/#{id}/cancel", headers: @auth
    assert_equal 10, @batch.reload.available_quantity
  end

  test "sans scope nurserio : 403" do
    bare = ApiToken.create!(user: users(:two), hub: @hub, name: "nu")
    get "/api/v1/nurserio/orders", headers: { "Authorization" => "Bearer #{bare.raw_token}" }
    assert_response :forbidden
  end
end
