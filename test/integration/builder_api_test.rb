require "test_helper"

# ISC-1137 (#1181) — l'API polymorphe sur une demande du Terranova Builder.
#
# Rien de neuf n'est routé : c'est `/api/v1/recordings` qui sert, parce que
# `BuilderRequest` est un recordable. Ce banc prouve que la surface est
# COMPLÈTE par construction — et que ce qui doit rester fermé l'est.
class BuilderApiTest < ActionDispatch::IntegrationTest
  setup do
    @wallon = users(:two)
    @wallonie = hubs(:wallonie)
    @jeton = ApiToken.create!(user: @wallon, hub: @wallonie, name: "test")
    @auth = { "Authorization" => "Bearer #{@jeton.raw_token}" }
    @projet = Project.builder
  end

  test "le type a un builder, une entrée OpenAPI et un scope d'API dérivé" do
    assert Api::V1::RecordingsController::BUILDERS.key?("BuilderRequest")
    enum = OpenapiGenerator.call.dig("components", "schemas", "Recording", "properties", "recordable_type", "enum")
    assert_includes enum, "BuilderRequest"

    # `ApiToken::SCOPES` dérive de `InterfaceGrant::INTERFACES` : `builder` y est
    # PAR CONSTRUCTION, pas parce qu'on l'y a recopié.
    assert_includes ApiToken::SCOPES, "builder"
    assert_includes InterfaceGrant::GLOBAL_INTERFACES, "builder"
  end

  test "créer une demande : le bucket est toujours le projet builder, contexte compris" do
    autre_projet = Project.create!(hub: @wallonie, name: "Leurre", kind: "circle", creator: @wallon)

    assert_difference -> { BuilderRequest.count }, 1 do
      post "/api/v1/recordings", headers: @auth, params: {
        type: "BuilderRequest", project_id: autre_projet.id, title: "Depuis un agent",
        kind: "need", body: "<div>Il me manque un export.</div>",
        page_url: "https://app.semisto.org/projects/3", route: "projects#show",
        interface: "projecto", origin_hub_id: @wallonie.id, viewport: "1440x900"
      }
    end
    assert_response :created

    corps = JSON.parse(response.body)["recording"]
    demande = Recording.find(corps["id"])
    assert_equal @projet.id, demande.bucket_id, "un project_id fourni est IGNORÉ : il n'y a qu'un bucket"
    assert_equal "need", corps.dig("builder_request", "kind")
    assert_equal "new", corps.dig("builder_request", "status")
    assert_equal "projects#show", corps.dig("builder_request", "route")
    assert_equal @wallonie.id, corps.dig("builder_request", "origin_hub_id")
    assert demande.subscribed?(@wallon)
    assert demande.events.exists?(action: "created")
  end

  test "l'index les rend depuis n'importe quel hub — c'est l'exception ISC-1133" do
    demande = composer!(creator: @wallon)
    catalan = User.create!(email_address: "cat-api@example.com", password: "password", first_name: "Nuria")
    Membership.create!(user: catalan, hub: hubs(:catalunya), role: "member")
    jeton_cat = ApiToken.create!(user: catalan, hub: hubs(:catalunya), name: "cat")

    [ @auth, { "Authorization" => "Bearer #{jeton_cat.raw_token}" } ].each do |entetes|
      get "/api/v1/recordings", headers: entetes, params: { type: "BuilderRequest" }
      assert_response :success
      assert_includes JSON.parse(response.body)["recordings"].map { |r| r["id"] }, demande.id
    end
  end

  test "builder_notes ne sort que pour un porteur de jeton bâtisseur" do
    demande = composer!(creator: @wallon)
    demande.recordable.update!(builder_notes: "<div>À voir avec Nova.</div>")

    get "/api/v1/recordings/#{demande.id}", headers: @auth
    assert_response :success
    assert_not JSON.parse(response.body)["recording"]["builder_request"].key?("builder_notes"),
      "la seule zone réservée du Builder ne fuit pas par l'API"

    grant!(@wallon, "builder", hub: @wallonie)
    get "/api/v1/recordings/#{demande.id}", headers: @auth
    assert_includes JSON.parse(response.body)["recording"].dig("builder_request", "builder_notes"), "Nova"
  end

  test "les refus : 401 sans jeton, 422 sur un type de demande inconnu, 404 à la corbeille" do
    get "/api/v1/recordings", params: { type: "BuilderRequest" }
    assert_response :unauthorized

    post "/api/v1/recordings", headers: @auth,
         params: { type: "BuilderRequest", title: "Bancale", kind: "wat" }
    assert_response :unprocessable_content

    demande = composer!(creator: @wallon)
    demande.trash!
    get "/api/v1/recordings/#{demande.id}", headers: @auth
    assert_response :not_found
  end

  test "l'édition par l'API lit la MÊME garde que l'écran" do
    demande = composer!(creator: users(:one))

    patch "/api/v1/recordings/#{demande.id}", headers: @auth, params: { title: "Détourné" }
    assert_response :forbidden
    assert_equal "not_editable", JSON.parse(response.body).dig("error", "code")

    grant!(@wallon, "builder", hub: @wallonie)
    patch "/api/v1/recordings/#{demande.id}", headers: @auth, params: { title: "Reformulé" }
    assert_response :success
    assert_equal "Reformulé", demande.reload.title
  end

  test "l'API ne fabrique pas de projet builder, et ne le jette pas" do
    post "/api/v1/projects", headers: @auth, params: { name: "Faux builder", kind: "builder" }
    assert_response :unprocessable_content
    assert_equal "builder_reserved", JSON.parse(response.body).dig("error", "code")
  end

  # Les gestes hérités de la spine, sur une demande : aucun code écrit pour eux.
  test "commenter, booster et mettre en favori par l'API" do
    demande = composer!(creator: users(:one))

    post "/api/v1/recordings/#{demande.id}/comments", headers: @auth, params: { body: "<div>Moi aussi</div>" }
    assert_response :created

    post "/api/v1/recordings/#{demande.id}/boost", headers: @auth, params: { content: "🙌" }
    assert_response :created

    post "/api/v1/recordings/#{demande.id}/bookmark", headers: @auth
    assert_response :created
    assert demande.bookmarked?(@wallon)
  end

  private

  def composer!(creator:, titre: "Une demande d'agent", kind: "bug")
    Recording.compose!(bucket: @projet, creator: creator,
                       recordable: BuilderRequest.new(kind: kind), title: titre)
  end
end
