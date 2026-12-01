require "test_helper"

# Gérer le catalogue botanique À DISTANCE (demande Michael, 2026-07-29) : jusqu'ici
# l'API savait lire, créer et modifier une fiche, mais pas la supprimer, ni toucher
# à ce qui fait la valeur d'une fiche — ses photos, ses liens vers PFAF ou Kew, ses
# noms vernaculaires. C'est pourtant le travail d'entretien quotidien d'une base.
class ApiPlantManagementTest < ActionDispatch::IntegrationTest
  # La base est gelée (étape 8) : ces tests éprouvent son écriture.
  setup    { lever_le_gel_des_plantes! }
  teardown { regeler_les_plantes! }

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    # Token Planto : interface GLOBALE, donc sans hub (InterfaceGrant::GLOBAL_INTERFACES).
    grant!(@user, :planto, hub: @hub) # ISC-372 — grant global, tracé depuis ce hub
    @token = ApiToken.create!(user: @user, hub: nil, name: "planto", scopes: %w[planto])
    # Token hub-scopé sans planto : lit le catalogue, ne l'écrit pas.
    @read_only = ApiToken.create!(user: @user, hub: @hub, name: "projecto", scopes: %w[projecto])
    @genus = Plant::Genus.create!(latin_name: "Amelanchier")
    @species = Plant::Species.create!(genus: @genus, latin_name: "Amelanchier alnifolia", plant_type: "shrub")
    @variety = Plant::Variety.create!(species: @species, latin_name: "Amelanchier alnifolia 'Smoky'")
  end

  def auth(token = @token) = { "Authorization" => "Bearer #{token.raw_token}" }

  # --- Pagination ----------------------------------------------------------

  test "the species index paginates and says where it is" do
    30.times { |i| Plant::Species.create!(latin_name: "Testus #{i}", plant_type: "shrub") }
    get "/api/v1/plant/species", params: { per_page: 10, page: 2 }, headers: auth
    assert_response :success
    body = response.parsed_body
    assert_equal 10, body["species"].size
    assert_equal 2, body["meta"]["page"]
    assert_equal 31, body["meta"]["total"]
    assert_equal 4, body["meta"]["pages"]
  end

  test "per_page is bounded so one call cannot ask for everything" do
    get "/api/v1/plant/species", params: { per_page: 5000 }, headers: auth
    assert_equal Api::V1::Plant::BaseController::MAX_PER_PAGE, response.parsed_body["meta"]["per_page"]
  end

  # --- Suppression ---------------------------------------------------------

  test "a species can be deleted with the planto scope" do
    @variety.destroy! # une fiche libre de tout usage
    delete "/api/v1/plant/species/#{@species.id}", headers: auth
    assert_response :no_content
    assert_not Plant::Species.exists?(@species.id)
  end

  # Migration vers le Designer (refonte, étape 7) : on relit d'abord les plantes
  # qu'on utilise vraiment — l'API dit donc où chaque espèce sert.
  test "the species list and sheet say where each species is used" do
    member = Member.create!(email: "concepteur@example.com", name: "Alice", locale: "fr")
    member.member_enrollments.create!(hub: @hub)
    member.plant_palettes.create!(name: "Lisière nord").add_species(@species, added_by: member)
    member.plant_palettes.create!(name: "Mare").add_species(@species, added_by: member)
    unused = Plant::Species.create!(genus: @genus, latin_name: "Amelanchier lamarckii", plant_type: "shrub")

    get "/api/v1/plant/species", params: { q: "Amelanchier" }, headers: auth
    assert_response :success
    usage = response.parsed_body["species"].to_h { [ _1["latin_name"], _1["usage"] ] }
    assert_equal({ "palettes" => 2, "design_palettes" => 0, "stock_batches" => 0, "specimens" => 0, "total" => 2 },
                 usage["Amelanchier alnifolia"])
    assert_equal 0, usage[unused.latin_name]["total"]

    get "/api/v1/plant/species/#{@species.id}", headers: auth
    assert_equal 2, response.parsed_body["species"]["usage"]["palettes"]
  end

  test "a species held by someone else is not deleted, and the API says who holds it" do
    member = Member.create!(email: "concepteur@example.com", name: "Alice", locale: "fr")
    member.member_enrollments.create!(hub: @hub)
    palette = member.plant_palettes.create!(name: "Lisière nord")
    palette.add_species(@species, added_by: member)

    delete "/api/v1/plant/species/#{@species.id}", headers: auth
    assert_response :conflict
    # Supprimer en silence casserait la palette d'un membre — on nomme ce qui retient.
    assert_match "palettes", response.parsed_body["error"]["used_by"].join(" ")
    assert Plant::Species.exists?(@species.id)
  end

  test "a genus holding species is not deleted either" do
    delete "/api/v1/plant/genera/#{@genus.id}", headers: auth
    assert_response :conflict
    assert Plant::Genus.exists?(@genus.id)
  end

  test "deletion is refused without the planto scope" do
    delete "/api/v1/plant/species/#{@species.id}", headers: auth(@read_only)
    assert_response :forbidden
    assert Plant::Species.exists?(@species.id)
  end

  # --- Annexes -------------------------------------------------------------

  test "photos, references, common names and notes are managed through the API" do
    # Un lien PFAF — exactement ce qui manquait pour entretenir une fiche à distance.
    post "/api/v1/plant/species/#{@species.id}/references", headers: auth,
         params: { reference_type: "pfaf", source: "PFAF", title: "Plants For A Future",
                   url: "https://pfaf.org/user/Plant.aspx?LatinName=Amelanchier+alnifolia" }
    assert_response :created
    reference = Plant::Reference.sole
    assert_equal @species, reference.target

    post "/api/v1/plant/species/#{@species.id}/photos", headers: auth,
         params: { url: "https://upload.wikimedia.org/photo.jpg", role: "fruit",
                   license: "CC BY-SA 4.0", attribution_author: "Jane Doe" }
    assert_response :created

    post "/api/v1/plant/species/#{@species.id}/common_names", headers: auth,
         params: { name: "Amélanchier à feuilles d'aulne", language: "fr" }
    assert_response :created

    get "/api/v1/plant/species/#{@species.id}/photos", headers: auth
    assert_equal 1, response.parsed_body["photos"].size
    assert_equal "https://upload.wikimedia.org/photo.jpg", response.parsed_body["photos"].first["display_url"]

    patch "/api/v1/plant/annexes/references/#{reference.id}", headers: auth, params: { title: "PFAF — fiche" }
    assert_equal "PFAF — fiche", reference.reload.title

    delete "/api/v1/plant/annexes/references/#{reference.id}", headers: auth
    assert_response :no_content
    assert_equal 0, Plant::Reference.count
  end

  test "annexes hang on genera and varieties too" do
    post "/api/v1/plant/genera/#{@genus.id}/common_names", headers: auth, params: { name: "Amélanchier" }
    assert_response :created
    post "/api/v1/plant/varieties/#{@variety.id}/notes", headers: auth,
         params: { content: "Très productive en sol frais.", language: "fr" }
    assert_response :created

    assert_equal @genus, Plant::CommonName.sole.target
    assert_equal @variety, Plant::Note.where(content: "Très productive en sol frais.").sole.target
  end

  test "writing an annex is refused without the planto scope" do
    post "/api/v1/plant/species/#{@species.id}/common_names", headers: auth(@read_only), params: { name: "X" }
    assert_response :forbidden
    assert_equal 0, Plant::CommonName.count
  end

  test "reading annexes stays open to any valid token" do
    Plant::CommonName.create!(target: @species, name: "Amélanchier", language: "fr")
    get "/api/v1/plant/species/#{@species.id}/common_names", headers: auth(@read_only)
    assert_response :success
    assert_equal 1, response.parsed_body["common_names"].size
  end

  test "an unknown annex kind or target is a 404, never a constantised class" do
    get "/api/v1/plant/species/#{@species.id}/hubs", headers: auth
    assert_response :not_found

    get "/api/v1/plant/species/999999/photos", headers: auth
    assert_response :not_found
  end
end
