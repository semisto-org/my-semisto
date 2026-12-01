require "test_helper"

# #1062 (ISC-963) — LA MISE EN AVANT PAR L'API.
#
# Rien n'est réécrit ici : le plafond et « membres du projet » vivent sur le
# modèle, cette porte-ci les rencontre. Ce banc-là existe pour le PROUVER — c'est
# exactement le scénario que la leçon spine décrit (« une garde de contrôleur
# seule se contourne par l'autre porte »), et le seul moyen de savoir qu'il ne se
# rejoue pas est de frapper la seconde porte.
class ApiSpotlightsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @membre = users(:two)   # membre du hub ET du projet
    @admin = users(:one)

    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin, access: "all_access")
    @project.project_memberships.create!(user: @membre)

    @token = ApiToken.create!(user: @membre, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @board = Recording.compose!(bucket: @project, creator: @membre, recordable: MessageBoard.new, title: "Annonces")
    @message = Recording.compose!(bucket: @project, creator: @membre, parent: @board,
                                  recordable: Message.new, title: "Point météo")
  end

  def un_message(titre)
    Recording.compose!(bucket: @project, creator: @membre, parent: @board, recordable: Message.new, title: titre)
  end

  # ── Les deux verbes ────────────────────────────────────────────────────────

  test "POST met en avant, DELETE retire" do
    post "/api/v1/recordings/#{@message.id}/spotlight", headers: @auth, as: :json
    assert_response :created
    assert JSON.parse(response.body)["spotlighted"]
    assert @message.reload.spotlighted?
    assert_equal @membre.id, @message.spotlighted_by_id

    delete "/api/v1/recordings/#{@message.id}/spotlight", headers: @auth, as: :json
    assert_response :success
    assert_not JSON.parse(response.body)["spotlighted"]
    assert_not @message.reload.spotlighted?
  end

  test "le geste passe par le MODÈLE, donc laisse une trace au journal" do
    assert_difference -> { Event.where(target: @message, action: "spotlighted").count }, 1 do
      post "/api/v1/recordings/#{@message.id}/spotlight", headers: @auth, as: :json
    end
  end

  test "un jeton sans le scope projecto n'y touche pas" do
    planto = ApiToken.create!(user: @membre, hub: @hub, name: "planto", scopes: %w[planto])
    post "/api/v1/recordings/#{@message.id}/spotlight",
         headers: { "Authorization" => "Bearer #{planto.raw_token}" }, as: :json
    assert_response :forbidden
    assert_not @message.reload.spotlighted?
  end

  # ── Le plafond, par CETTE porte aussi ──────────────────────────────────────

  test "la onzième mise en avant est refusée par l'API, avec son code" do
    Recording::SPOTLIGHT_CAP.times { |i| un_message("M#{i}").spotlight!(by: @membre) }

    post "/api/v1/recordings/#{@message.id}/spotlight", headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "spotlight_cap", JSON.parse(response.body).dig("error", "code")
    assert_equal Recording::SPOTLIGHT_CAP, JSON.parse(response.body).dig("error", "cap")
    assert_not @message.reload.spotlighted?
  end

  # ── « Membres du projet », par CETTE porte aussi ───────────────────────────

  test "un porteur de jeton hors du projet est refusé, même s'il VOIT le projet" do
    hors = User.create!(email_address: "hors-api@example.com", password: "password-secrete")
    Membership.create!(user: hors, hub: @hub, role: "member")
    jeton = ApiToken.create!(user: hors, hub: @hub, name: "hors", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{jeton.raw_token}" }

    # Il lit bien le recording (le projet est all_access) …
    get "/api/v1/recordings/#{@message.id}", headers: auth, as: :json
    assert_response :success

    # … mais il n'écrit pas dedans.
    post "/api/v1/recordings/#{@message.id}/spotlight", headers: auth, as: :json
    assert_response :forbidden
    assert_equal "spotlight_members_only", JSON.parse(response.body).dig("error", "code")
    assert_not @message.reload.spotlighted?
  end

  test "un type sans page à lui est refusé par l'API" do
    commentaire = @message.comment!(creator: @membre, body: "<div>Bien reçu</div>")
    post "/api/v1/recordings/#{commentaire.id}/spotlight", headers: @auth, as: :json
    assert_response :forbidden
    assert_not commentaire.reload.spotlighted?
  end

  test "un recording d'un autre hub reste introuvable" do
    autre_hub = hubs(:catalunya)
    autre_projet = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "circle", creator: @admin)
    board = Recording.compose!(bucket: autre_projet, creator: @admin, recordable: MessageBoard.new, title: "B")
    ailleurs = Recording.compose!(bucket: autre_projet, creator: @admin, parent: board,
                                  recordable: Message.new, title: "Hors hub")

    post "/api/v1/recordings/#{ailleurs.id}/spotlight", headers: @auth, as: :json
    assert_response :not_found
    assert_not ailleurs.reload.spotlighted?
  end

  # ── Le champ sérialisé, et l'OpenAPI ───────────────────────────────────────

  test "le recording sérialisé porte l'état de mise en avant" do
    get "/api/v1/recordings/#{@message.id}", headers: @auth, as: :json
    assert_response :success
    corps = JSON.parse(response.body)["recording"]
    assert corps.key?("spotlighted_at"), "le champ existe même quand il est nul"
    assert_nil corps["spotlighted_at"]

    @message.spotlight!(by: @membre)
    get "/api/v1/recordings/#{@message.id}", headers: @auth, as: :json
    corps = JSON.parse(response.body)["recording"]
    assert_not_nil corps["spotlighted_at"]
    assert_equal @membre.id, corps["spotlighted_by_id"]
  end

  test "l'OpenAPI SERVI décrit les deux verbes et le champ" do
    get "/api/v1/openapi", headers: @auth, as: :json
    assert_response :success
    spec = JSON.parse(response.body)

    chemin = spec.dig("paths", "/recordings/{id}/spotlight")
    assert chemin, "le geste doit figurer dans l'OpenAPI servi, pas seulement dans les routes"
    assert chemin["post"], "POST /recordings/{id}/spotlight"
    assert chemin["delete"], "DELETE /recordings/{id}/spotlight"

    proprietes = spec.dig("components", "schemas", "Recording", "properties")
    assert proprietes.key?("spotlighted_at")
    assert proprietes.key?("spotlighted_by_id")
  end

  test "les routes des deux verbes existent réellement" do
    assert_equal({ controller: "api/v1/recordings", action: "spotlight", id: @message.id.to_s },
                 Rails.application.routes.recognize_path("/api/v1/recordings/#{@message.id}/spotlight", method: :post))
    assert_equal({ controller: "api/v1/recordings", action: "unspotlight", id: @message.id.to_s },
                 Rails.application.routes.recognize_path("/api/v1/recordings/#{@message.id}/spotlight", method: :delete))
  end
end
