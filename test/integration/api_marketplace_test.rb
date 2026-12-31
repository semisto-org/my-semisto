require "test_helper"

# 2026-10-29 — la marketplace des membres en lecture par jeton (étape 4) : les
# annonces en ligne du hub du jeton, et les échanges du porteur seulement.
class ApiMarketplaceTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one).member
    @seller = members(:two_member)
    @seller.update!(name: "Mohammad Ali")
    @auth = request_headers(users(:one))
    @fig = listing!(title: "Figuier greffé")
    @tool = listing!(kind: "rental", title: "Taille-haie", location: "Ciney")
    @archived = listing!(title: "Vieux sécateur")
    @archived.update!(status: "archived")
  end

  def request_headers(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}")
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def json = JSON.parse(response.body)

  def listing!(member: @seller, **attrs)
    MarketplaceListing.create!({ hub: @hub, member: member, kind: "product", price_semos: "1", donation_euros: "20",
                                 stock: 5, location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true }.merge(attrs))
  end

  test "les annonces en ligne du hub, cherchables et filtrables ; une annonce archivée d'un autre reste cachée" do
    get "/api/v1/marketplace/listings", headers: @auth
    assert_response :success
    assert_equal [ "Taille-haie", "Figuier greffé" ], json["marketplace_listings"].map { _1["title"] }
    assert_equal 2, json["total"]
    fig = json["marketplace_listings"].last
    assert_equal [ 100, 2000, false, "Mohammad Ali", false ], fig.values_at("price_semos_cents", "donation_cents", "validated", "author", "mine").tap { _1[3] = _1[3]["name"] }
    assert_match %r{/marketplace/#{@fig.id}\z}, fig["url"]

    get "/api/v1/marketplace/listings", params: { q: "ciney" }, headers: @auth
    assert_equal [ @tool.id ], json["marketplace_listings"].map { _1["id"] }
    get "/api/v1/marketplace/listings", params: { kind: "product", limit: 1 }, headers: @auth
    assert_equal [ [ @fig.id ], 1, 1 ], [ json["marketplace_listings"].map { _1["id"] }, json["total"], json["limit"] ]

    get "/api/v1/marketplace/listings/#{@archived.id}", headers: @auth
    assert_response :not_found
    get "/api/v1/marketplace/listings", params: { mine: true }, headers: request_headers(users(:two))
    assert_equal 3, json["total"], "mine=true : les siennes, dans tous leurs états"
  end

  test "une location montre ses dates tenues ; MES échanges, et rien de ceux des autres" do
    from = Date.current + 2
    order = MarketplaceOrder.request!(listing: @tool, buyer: @me, starts_on: from, ends_on: from + 2, payment_kind: "semos")
    order.accept!
    MarketplaceOrder.request!(listing: @fig, buyer: @me, quantity: 2, payment_kind: "donation")

    get "/api/v1/marketplace/listings/#{@tool.id}", headers: @auth
    assert_response :success
    assert_equal [ { "starts_on" => from.iso8601, "ends_on" => (from + 2).iso8601 } ], json.dig("marketplace_listing", "booked_periods")
    assert json.dig("marketplace_listing", "per_day")

    get "/api/v1/my/marketplace/orders", headers: @auth
    assert_equal [ "requested", "accepted" ], json["marketplace_orders"].map { _1["status"] }
    rental = json["marketplace_orders"].last
    assert_equal [ "buyer", 3, from.iso8601, 300, "Mohammad Ali" ],
      [ rental["role"], rental["quantity"], rental["starts_on"], rental["amount_cents"], rental.dig("seller", "name") ]
    get "/api/v1/my/marketplace/orders", params: { status: "accepted" }, headers: @auth
    assert_equal [ order.id ], json["marketplace_orders"].map { _1["id"] }

    get "/api/v1/my/marketplace/orders", params: { role: "seller" }, headers: request_headers(users(:two))
    assert_equal 2, json["marketplace_orders"].size
    stranger = User.create!(full_name: "Lou Petit", email_address: "lou@example.com", password: "password123lou")
    @hub.memberships.create!(user: stranger, role: "member")
    get "/api/v1/my/marketplace/orders/#{order.id}", headers: request_headers(stranger)
    assert_response :not_found
  end

  test "l'OpenAPI décrit les deux lectures" do
    get "/api/v1/openapi.json"
    paths = json["paths"]
    %w[/marketplace/listings /marketplace/listings/{id} /my/marketplace/orders /my/marketplace/orders/{id}].each do |path|
      assert paths.dig(path, "get"), "#{path} manque à l'OpenAPI"
    end
  end
end
