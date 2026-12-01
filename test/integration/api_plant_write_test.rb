require "test_helper"

# Phase 7 (écriture) — le catalogue botanique GLOBAL s'écrit par l'API : routine
# d'audit des fiches + dépôt d'illustrations. Lecture inchangée (tout token valide) ;
# écriture derrière le scope `planto` (interface globale, sans hub — ISC-225).
class ApiPlantWriteTest < ActionDispatch::IntegrationTest
  # La base est gelée (étape 8) : ces tests éprouvent son écriture.
  setup    { lever_le_gel_des_plantes! }
  teardown { regeler_les_plantes! }

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    # Token Planto : interface GLOBALE, donc sans hub (InterfaceGrant::GLOBAL_INTERFACES).
    grant!(@user, :planto, hub: @hub) # ISC-372 — grant global, tracé depuis ce hub
    @planto = ApiToken.create!(user: @user, hub: nil, name: "planto", scopes: %w[planto])
    @auth = { "Authorization" => "Bearer #{@planto.raw_token}" }
    # Token hub-scopé SANS planto : lit le catalogue, ne l'écrit pas.
    @projecto = ApiToken.create!(user: @user, hub: @hub, name: "projecto", scopes: %w[projecto])
    @read_auth = { "Authorization" => "Bearer #{@projecto.raw_token}" }

    @genus = Plant::Genus.create!(latin_name: "Malus")
    @species = Plant::Species.create!(genus: @genus, latin_name: "Malus domestica")
    @variety = Plant::Variety.create!(species: @species, latin_name: "Reinette")
  end

  # ── La lecture reste ouverte (comportement actuel conservé) ─────────────────

  test "reading the catalog still works with any valid token, without the planto scope" do
    get "/api/v1/plant/species", headers: @read_auth
    assert_response :success
    get "/api/v1/plant/genera/#{@genus.id}", headers: @read_auth
    assert_response :success
    get "/api/v1/plant/varieties/#{@variety.id}", headers: @read_auth
    assert_response :success
  end

  # ── L'écriture exige le scope planto ───────────────────────────────────────

  test "writing without the planto scope is forbidden" do
    post "/api/v1/plant/genera", params: { latin_name: "Prunus" }, headers: @read_auth
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")

    patch "/api/v1/plant/species/#{@species.id}", params: { description: "hack" }, headers: @read_auth
    assert_response :forbidden

    post "/api/v1/plant/varieties", params: { latin_name: "X" }, headers: @read_auth
    assert_response :forbidden
  end

  test "writing without any token is unauthorized" do
    post "/api/v1/plant/genera", params: { latin_name: "Prunus" }
    assert_response :unauthorized
  end

  # ── Genres ─────────────────────────────────────────────────────────────────

  test "creates and updates a genus" do
    assert_difference -> { Plant::Genus.count }, 1 do
      post "/api/v1/plant/genera",
           params: { latin_name: "Prunus", common_name: "Prunier", description: "Rosacées" },
           headers: @auth
    end
    assert_response :created
    id = JSON.parse(response.body)["genus"]["id"]

    patch "/api/v1/plant/genera/#{id}",
          params: { wikipedia_url: "https://fr.wikipedia.org/wiki/Prunus" }, headers: @auth
    assert_response :success
    assert_equal "https://fr.wikipedia.org/wiki/Prunus", Plant::Genus.find(id).wikipedia_url
  end

  test "a genus without latin_name returns 422" do
    post "/api/v1/plant/genera", params: { common_name: "Sans nom" }, headers: @auth
    assert_response :unprocessable_content
    body = JSON.parse(response.body)
    assert_equal "invalid", body.dig("error", "code")
    assert body.dig("error", "messages").any?
  end

  # ── Espèces (dont champs jsonb et audited_at) ──────────────────────────────

  test "creates a species with its rich botanical fields, including jsonb" do
    post "/api/v1/plant/species",
         params: { latin_name: "Prunus avium", genus_id: @genus.id, plant_type: "tree",
                   common_names_fr: "Merisier", edible_rating: 4,
                   edible_parts: %w[fruit], exposures: %w[sun],
                   resource_parts: { edible: %w[fruit] },
                   audited_at: "2026-07-14T02:00:00Z" },
         headers: @auth
    assert_response :created
    species = Plant::Species.find(JSON.parse(response.body)["species"]["id"])
    assert_equal "tree", species.plant_type
    assert_equal 4, species.edible_rating
    assert_equal %w[fruit], species.edible_parts
    assert_equal({ "edible" => [ "fruit" ] }, species.resource_parts)
    assert species.audited_at.present?
  end

  test "updates a species" do
    patch "/api/v1/plant/species/#{@species.id}",
          params: { description: "Pommier commun", hardiness: "-25", harvest_months: %w[9 10] },
          headers: @auth
    assert_response :success
    @species.reload
    assert_equal "Pommier commun", @species.description
    assert_equal %w[9 10], @species.harvest_months
  end

  test "an out-of-range edible_rating returns 422" do
    patch "/api/v1/plant/species/#{@species.id}", params: { edible_rating: 9 }, headers: @auth
    assert_response :unprocessable_content
  end

  # ── Illustration (multipart) ───────────────────────────────────────────────

  test "attaches the botanical illustration as multipart on update" do
    file = Rack::Test::UploadedFile.new(StringIO.new("fake-png"), "image/png", original_filename: "malus.png")
    patch "/api/v1/plant/species/#{@species.id}",
          params: { silhouette_illustration: file }, headers: @auth
    assert_response :success
    body = JSON.parse(response.body)["species"]
    assert body["silhouette_illustration_attached"]
    assert body["silhouette_illustration_url"].present?
    assert @species.reload.silhouette_illustration.attached?
  end

  test "attaches the botanical illustration as multipart on create" do
    file = Rack::Test::UploadedFile.new(StringIO.new("fake-png"), "image/png", original_filename: "prunus.png")
    post "/api/v1/plant/species",
         params: { latin_name: "Prunus spinosa", plant_type: "shrub", silhouette_illustration: file },
         headers: @auth
    assert_response :created
    assert Plant::Species.find(JSON.parse(response.body)["species"]["id"]).silhouette_illustration.attached?
  end

  # ── Variétés ───────────────────────────────────────────────────────────────

  test "creates and updates a variety" do
    post "/api/v1/plant/varieties",
         params: { latin_name: "Belle de Boskoop", species_id: @species.id, taste_rating: 5,
                   labels: %w[ancienne], maturity: "octobre" },
         headers: @auth
    assert_response :created
    variety = Plant::Variety.find(JSON.parse(response.body)["variety"]["id"])
    assert_equal @species.id, variety.species_id
    assert_equal %w[ancienne], variety.labels

    patch "/api/v1/plant/varieties/#{variety.id}", params: { storage_life: "6 mois" }, headers: @auth
    assert_response :success
    assert_equal "6 mois", variety.reload.storage_life
  end

  # ── Suppression : ouverte, mais jamais destructrice ────────────────────────
  #
  # Décision RENVERSÉE le 2026-07-29 (demande Michael : « tous les endpoints API qui
  # permettent de gérer la base à distance »). Le référentiel n'est plus protégé par
  # l'ABSENCE de DELETE — un doublon d'import devait pouvoir se retirer — mais par un
  # garde-fou qui refuse de supprimer une fiche que quelqu'un utilise. Couverture
  # détaillée dans api_plant_management_test.rb.

  test "DELETE is exposed on the catalog and guarded, not forbidden" do
    %w[genera species varieties].each do |level|
      assert_nothing_raised do
        Rails.application.routes.recognize_path("/api/v1/plant/#{level}/1", method: :delete)
      end
    end
  end

  # ── OpenAPI ────────────────────────────────────────────────────────────────

  test "the write endpoints are published in the OpenAPI spec" do
    spec = OpenapiGenerator.call
    assert spec["paths"]["/plant/genera"].key?("post")
    assert spec["paths"]["/plant/genera/{id}"].key?("patch")
    assert spec["paths"]["/plant/species"].key?("post")
    assert spec["paths"]["/plant/species/{id}"].key?("patch")
    assert spec["paths"]["/plant/varieties"].key?("post")
    assert spec["paths"]["/plant/varieties/{id}"].key?("patch")
    assert_not spec["paths"]["/plant/species/{id}"].key?("delete")
  end
end
