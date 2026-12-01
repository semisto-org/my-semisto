require "test_helper"

# ISC-1154 (#1183) — L'API DÉDIÉE DU BUILDER : PARITÉ DE GESTE.
#
# Ce banc ne mesure pas « est-ce que ça répond 200 » : il mesure que l'API
# rencontre LES MÊMES REFUS que l'écran, au même endroit, parce que ce sont les
# mêmes méthodes de modèle. Un scope qui manquerait ici serait une porte dérobée
# sur des pouvoirs de bâtisseur.
class ApiBuilderTriageTest < ActionDispatch::IntegrationTest
  setup do
    @wallon = users(:two)
    @wallonie = hubs(:wallonie)
    @projet = Project.builder
    @jeton = ApiToken.create!(user: @wallon, hub: @wallonie, name: "test")
    @auth = { "Authorization" => "Bearer #{@jeton.raw_token}" }
  end

  # Le jeton de BÂTISSEUR : il PORTE le scope, et son porteur a le grant. Les
  # deux sont nécessaires — `ApiToken#scope?` les intersecte à chaque appel, si
  # bien qu'un jeton `builder` émis par quelqu'un sans grant est inerte (ISC-372).
  def auth_batisseur
    @auth_batisseur ||= begin
      grant!(@wallon, "builder", hub: @wallonie)
      jeton = ApiToken.create!(user: @wallon, hub: @wallonie, name: "bâtisseur",
                               scopes: %w[projecto builder])
      { "Authorization" => "Bearer #{jeton.raw_token}" }
    end
  end

  # ── Le vote ────────────────────────────────────────────────────────────────

  test "POST/DELETE vote : l'état revient dans la réponse, et la voix abonne" do
    demande = composer!(creator: users(:one))

    assert_difference -> { BuilderVote.count }, 1 do
      post "/api/v1/builder/requests/#{demande.id}/vote", headers: @auth
    end
    assert_response :created
    corps = JSON.parse(response.body)
    assert corps["voted"]
    assert_equal 1, corps["voters_count"]
    assert demande.subscribed?(@wallon), "par l'API comme à l'écran, la voix ABONNE"

    delete "/api/v1/builder/requests/#{demande.id}/vote", headers: @auth
    assert_response :success
    assert_not JSON.parse(response.body)["voted"]
    assert demande.subscribed?(@wallon), "le retrait garde l'abonnement"
  end

  test "voter sa propre demande : 422 own_request" do
    mienne = composer!(creator: @wallon)

    post "/api/v1/builder/requests/#{mienne.id}/vote", headers: @auth
    assert_response :unprocessable_content
    assert_equal "own_request", JSON.parse(response.body).dig("error", "code")
  end

  test "les refus d'accès : 401 sans jeton, 404 hors portée" do
    demande = composer!(creator: users(:one))

    post "/api/v1/builder/requests/#{demande.id}/vote"
    assert_response :unauthorized

    demande.trash!
    post "/api/v1/builder/requests/#{demande.id}/vote", headers: @auth
    assert_response :not_found
  end

  # ── L'index, lu par la MÊME lentille que l'écran ───────────────────────────

  test "l'index trie, filtre et exclut comme la lentille" do
    vivante = composer!(creator: users(:one), titre: "La vivante")
    fusionnee = composer!(creator: users(:one), titre: "La fusionnée")
    fusionnee.recordable.update!(status: "merged", merged_into: vivante.recordable)
    idee = composer!(creator: users(:one), titre: "Une idée", kind: "idea")

    get "/api/v1/builder/requests", headers: @auth
    assert_response :success
    corps = JSON.parse(response.body)
    ids = corps["requests"].map { |r| r["id"] }
    assert_includes ids, vivante.id
    assert_not_includes ids, fusionnee.id, "la même exclusion par défaut qu'à l'écran"
    assert_equal "top", corps["sort"]

    get "/api/v1/builder/requests", headers: @auth, params: { kind: "idea" }
    assert_equal [ idee.id ], JSON.parse(response.body)["requests"].map { |r| r["id"] }

    get "/api/v1/builder/requests", headers: @auth, params: { status: "merged" }
    assert_equal [ fusionnee.id ], JSON.parse(response.body)["requests"].map { |r| r["id"] }
  end

  test "« unanswered » est ignoré sans le scope builder, et mord avec" do
    muette = composer!(creator: users(:one), titre: "Restée muette")
    repondue = composer!(creator: users(:one), titre: "Déjà répondue")
    repondue.comment!(creator: batisseur!, body: "<div>On regarde.</div>")

    get "/api/v1/builder/requests", headers: @auth, params: { unanswered: 1 }
    ids = JSON.parse(response.body)["requests"].map { |r| r["id"] }
    assert_includes ids, repondue.id, "sans le grant, le paramètre est ignoré — pas refusé"

    get "/api/v1/builder/requests", headers: auth_batisseur, params: { unanswered: 1 }
    assert_equal [ muette.id ], JSON.parse(response.body)["requests"].map { |r| r["id"] }
  end

  # ── Les étiquettes ─────────────────────────────────────────────────────────

  test "PUT tags remplace l'ensemble, sous le scope builder seulement" do
    demande = composer!(creator: users(:one))

    put "/api/v1/builder/requests/#{demande.id}/tags", headers: @auth, params: { tags: [ "mobile" ] }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")

    put "/api/v1/builder/requests/#{demande.id}/tags", headers: auth_batisseur, params: { tags: %w[mobile calendrier] }
    assert_response :success
    assert_equal %w[calendrier mobile], JSON.parse(response.body)["tags"].sort

    # REMPLACE : « calendrier » disparaît, « agenda » naît.
    put "/api/v1/builder/requests/#{demande.id}/tags", headers: auth_batisseur, params: { tags: %w[mobile agenda] }
    assert_equal %w[agenda mobile], demande.recordable.reload.tags.map(&:name).sort
  end

  test "GET /builder/tags rend le vocabulaire du hub produit avec ses comptes" do
    demande = composer!(creator: users(:one))
    demande.recordable.tag!("mobile", by: batisseur!)

    get "/api/v1/builder/tags", headers: @auth
    assert_response :success
    ligne = JSON.parse(response.body)["tags"].find { |t| t["name"] == "mobile" }
    assert_equal 1, ligne["requests_count"]
  end

  # ── La fusion ──────────────────────────────────────────────────────────────

  test "POST merge : scope builder, union des voix, et 422 cannot_merge avec sa raison" do
    doublon = composer!(creator: users(:one), titre: "La doublon")
    maitresse = composer!(creator: users(:one), titre: "La maîtresse")

    post "/api/v1/builder/requests/#{doublon.id}/merge", headers: @auth, params: { into: maitresse.id }
    assert_response :forbidden

    post "/api/v1/builder/requests/#{doublon.id}/merge", headers: auth_batisseur, params: { into: doublon.id }
    assert_response :unprocessable_content
    corps = JSON.parse(response.body)
    assert_equal "cannot_merge", corps.dig("error", "code")
    assert_equal "self_merge", corps.dig("error", "reason")

    post "/api/v1/builder/requests/#{doublon.id}/merge", headers: auth_batisseur, params: { into: maitresse.id }
    assert_response :success
    assert_equal "merged", doublon.recordable.reload.status
    assert_equal maitresse.recordable.id, JSON.parse(response.body)["merged_into_id"]
  end

  # ── Le serializer ──────────────────────────────────────────────────────────

  test "le bloc builder_request porte tags, voted, voters_count et merged_into_id" do
    demande = composer!(creator: users(:one))
    demande.recordable.tag!("mobile", by: batisseur!)
    demande.recordable.vote!(@wallon)

    get "/api/v1/recordings/#{demande.id}", headers: @auth
    assert_response :success
    bloc = JSON.parse(response.body).dig("recording", "builder_request")
    assert_equal [ "mobile" ], bloc["tags"]
    assert bloc["voted"]
    assert_equal 1, bloc["voters_count"]
    assert_nil bloc["merged_into_id"]
  end

  # ── Les notes internes par l'API ───────────────────────────────────────────

  test "PATCH builder_notes : 403 sans le scope, écrit avec — même sur SA propre demande" do
    mienne = composer!(creator: @wallon)

    patch "/api/v1/recordings/#{mienne.id}", headers: @auth, params: { builder_notes: "<div>Forcé</div>" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    assert_empty mienne.recordable.reload.builder_notes.to_s,
      "l'auteur passe la garde d'édition, mais pas celle de la zone réservée"

    patch "/api/v1/recordings/#{mienne.id}", headers: auth_batisseur, params: { builder_notes: "<div>Doublon de #12.</div>" }
    assert_response :success
    assert_includes mienne.recordable.reload.builder_notes.to_s, "Doublon de #12"
  end

  # ── OpenAPI ────────────────────────────────────────────────────────────────

  test "l'OpenAPI documente les quatre routes neuves" do
    spec = OpenapiGenerator.call
    %w[/builder/requests /builder/requests/{id}/vote /builder/requests/{id}/tags
       /builder/requests/{id}/merge /builder/tags].each do |chemin|
      assert spec["paths"].key?(chemin), "#{chemin} absent de l'OpenAPI"
    end
    assert_equal BuilderRequestQuery::SORTS,
                 spec.dig("paths", "/builder/requests", "get", "parameters").first.dig("schema", "enum")
  end

  private

  def composer!(creator:, titre: "Une demande d'agent", kind: "bug")
    Recording.compose!(bucket: @projet, creator: creator,
                       recordable: BuilderRequest.new(kind: kind), title: titre)
  end

  def batisseur!
    @batisseur ||= User.create!(email_address: "batisseur-api@example.com", password: "password",
                                first_name: "Bea").tap do |user|
      InterfaceGrant.create!(user: user, interface: "builder", hub: nil)
    end
  end
end
