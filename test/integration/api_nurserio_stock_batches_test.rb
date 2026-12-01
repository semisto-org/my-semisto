require "test_helper"

# Surface API dédiée de Nurserio (ISC-224/225) : les lots de stock ne sont pas des
# recordables. Hub-scopés VIA leur site, derrière le scope `nurserio`.
class ApiNurserioStockBatchesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :nurserio, hub: @hub) # ISC-372
    @token = ApiToken.create!(user: @user, hub: @hub, name: "nursery", scopes: %w[nurserio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @site = Nursery::Site.create!(hub: @hub, name: "Pépinière d'Yvoir")
    @container = Nursery::Container.create!(hub: @hub, name: "Godet 9cm", short_name: "G9")
    @genus = Plant::Genus.create!(latin_name: "Malus")
    @species = Plant::Species.create!(genus: @genus, latin_name: "Malus domestica")
    @variety = Plant::Variety.create!(species: @species, latin_name: "Reinette")
    @batch = Nursery::StockBatch.create!(site: @site, species: @species, container: @container,
                                         quantity: 10, available_quantity: 10, price_cents: 1_200)
  end

  # ── Auth & scope ───────────────────────────────────────────────────────────

  test "requires a valid token" do
    get "/api/v1/nurserio/stock_batches"
    assert_response :unauthorized
  end

  test "refuses a token without the nurserio scope" do
    projecto = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/nurserio/stock_batches", headers: { "Authorization" => "Bearer #{projecto.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  # ── Lecture ────────────────────────────────────────────────────────────────

  test "lists the stock batches of the current hub" do
    get "/api/v1/nurserio/stock_batches", headers: @auth
    assert_response :success
    assert_includes JSON.parse(response.body)["stock_batches"].map { |b| b["id"] }, @batch.id
  end

  test "hub isolation: a batch of another hub is invisible and 404 on show" do
    foreign_site = Nursery::Site.create!(hub: @other_hub, name: "Étrangère")
    foreign = Nursery::StockBatch.create!(site: foreign_site, species: @species, quantity: 5, available_quantity: 5)

    get "/api/v1/nurserio/stock_batches", headers: @auth
    assert_not_includes JSON.parse(response.body)["stock_batches"].map { |b| b["id"] }, foreign.id

    get "/api/v1/nurserio/stock_batches/#{foreign.id}", headers: @auth
    assert_response :not_found
  end

  test "shows a full batch with its botanical, container and site references" do
    get "/api/v1/nurserio/stock_batches/#{@batch.id}", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)["stock_batch"]
    assert_equal "Malus domestica", body["species_latin_name"]
    assert_equal "G9", body["container_name"]
    assert_equal "Pépinière d'Yvoir", body["site_name"]
    assert_equal 10, body["available_quantity"]
    assert_equal 0, body["reserved_quantity"]
    assert_equal 1_200, body["price_cents"]
  end

  test "filters by site, species, variety and stock presence" do
    empty = Nursery::StockBatch.create!(site: @site, species: @species, variety: @variety,
                                        quantity: 0, available_quantity: 0)

    get "/api/v1/nurserio/stock_batches", params: { in_stock: "true" }, headers: @auth
    ids = JSON.parse(response.body)["stock_batches"].map { |b| b["id"] }
    assert_includes ids, @batch.id
    assert_not_includes ids, empty.id

    get "/api/v1/nurserio/stock_batches", params: { variety_id: @variety.id }, headers: @auth
    assert_equal [ empty.id ], JSON.parse(response.body)["stock_batches"].map { |b| b["id"] }

    get "/api/v1/nurserio/stock_batches", params: { site_id: @site.id }, headers: @auth
    assert_equal 2, JSON.parse(response.body)["stock_batches"].size

    get "/api/v1/nurserio/stock_batches", params: { species_id: @species.id }, headers: @auth
    assert_equal 2, JSON.parse(response.body)["stock_batches"].size
  end

  test "a soft-deleted batch disappears from the catalog" do
    @batch.soft_delete!
    get "/api/v1/nurserio/stock_batches", headers: @auth
    assert_not_includes JSON.parse(response.body)["stock_batches"].map { |b| b["id"] }, @batch.id
  end

  # ── Écriture ───────────────────────────────────────────────────────────────

  test "creates a stock batch" do
    assert_difference -> { Nursery::StockBatch.count }, 1 do
      post "/api/v1/nurserio/stock_batches",
           params: { site_id: @site.id, species_id: @species.id, variety_id: @variety.id,
                     container_id: @container.id, quantity: 30, available_quantity: 25,
                     price_cents: 1_500, growth_stage: "established" },
           headers: @auth
    end
    assert_response :created
    body = JSON.parse(response.body)["stock_batch"]
    assert_equal 25, body["available_quantity"]
    assert_equal "established", body["growth_stage"]
    assert_equal 0, body["reserved_quantity"]
  end

  test "updates quantities, price and growth stage" do
    patch "/api/v1/nurserio/stock_batches/#{@batch.id}",
          params: { available_quantity: 3, price_cents: 1_800, growth_stage: "mature" },
          headers: @auth
    assert_response :success
    @batch.reload
    assert_equal 3, @batch.available_quantity
    assert_equal 1_800, @batch.price_cents
    assert_equal "mature", @batch.growth_stage
  end

  # L'invariant du modèle : la réservation appartient à la machine d'états des
  # commandes. Le catalogue qui tente d'y toucher est refusé, pas ignoré.
  test "refuses to write reserved_quantity (driven by orders)" do
    patch "/api/v1/nurserio/stock_batches/#{@batch.id}",
          params: { reserved_quantity: 7 }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "reserved_quantity_readonly", JSON.parse(response.body).dig("error", "code")
    assert_equal 0, @batch.reload.reserved_quantity
  end

  test "refuses to create with reserved_quantity" do
    post "/api/v1/nurserio/stock_batches",
         params: { site_id: @site.id, species_id: @species.id, quantity: 5,
                   available_quantity: 5, reserved_quantity: 2 },
         headers: @auth
    assert_response :unprocessable_content
    assert_equal "reserved_quantity_readonly", JSON.parse(response.body).dig("error", "code")
  end

  test "refuses a site or container of another hub (hub isolation)" do
    foreign_site = Nursery::Site.create!(hub: @other_hub, name: "Étrangère")
    post "/api/v1/nurserio/stock_batches",
         params: { site_id: foreign_site.id, species_id: @species.id, quantity: 1, available_quantity: 1 },
         headers: @auth
    assert_response :unprocessable_content

    foreign_container = Nursery::Container.create!(hub: @other_hub, name: "C étranger")
    post "/api/v1/nurserio/stock_batches",
         params: { site_id: @site.id, container_id: foreign_container.id, species_id: @species.id,
                   quantity: 1, available_quantity: 1 },
         headers: @auth
    assert_response :unprocessable_content
  end

  test "an invalid growth stage returns 422" do
    post "/api/v1/nurserio/stock_batches",
         params: { site_id: @site.id, species_id: @species.id, growth_stage: "bogus",
                   quantity: 1, available_quantity: 1 },
         headers: @auth
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")
  end

  test "cannot update a batch of another hub" do
    foreign_site = Nursery::Site.create!(hub: @other_hub, name: "Étrangère")
    foreign = Nursery::StockBatch.create!(site: foreign_site, species: @species, quantity: 5, available_quantity: 5)
    patch "/api/v1/nurserio/stock_batches/#{foreign.id}", params: { available_quantity: 0 }, headers: @auth
    assert_response :not_found
    assert_equal 5, foreign.reload.available_quantity
  end

  # ── Référentiels ───────────────────────────────────────────────────────────

  test "lists the hub's sites and containers, isolated from other hubs" do
    Nursery::Site.create!(hub: @other_hub, name: "Étrangère")
    Nursery::Container.create!(hub: @other_hub, name: "C étranger")

    get "/api/v1/nurserio/sites", headers: @auth
    assert_response :success
    assert_equal [ @site.id ], JSON.parse(response.body)["sites"].map { |s| s["id"] }

    get "/api/v1/nurserio/containers", headers: @auth
    assert_response :success
    containers = JSON.parse(response.body)["containers"]
    assert_equal [ @container.id ], containers.map { |c| c["id"] }
    assert_equal "G9", containers.first["display_name"]
  end

  # ── OpenAPI ────────────────────────────────────────────────────────────────

  test "the nurserio endpoints are published in the OpenAPI spec" do
    spec = OpenapiGenerator.call
    assert spec["paths"].key?("/nurserio/stock_batches")
    assert spec["paths"]["/nurserio/stock_batches"].key?("post")
    assert spec["paths"]["/nurserio/stock_batches/{id}"].key?("patch")
    assert spec["paths"].key?("/nurserio/sites")
    assert spec["paths"].key?("/nurserio/containers")
    %w[Nursery::StockBatch Nursery::Site Nursery::Container].each do |schema|
      assert spec.dig("components", "schemas", schema), "#{schema} absent de l'OpenAPI"
    end
  end
end
