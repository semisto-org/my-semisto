require "test_helper"

# ISC-1163 (#1184) — LE SUIVI PAR L'API : PARITÉ DE GESTE.
#
# Ce banc ne mesure pas « est-ce que ça répond 200 » : il mesure que l'API
# rencontre LES MÊMES REFUS que l'écran, au même endroit, parce que ce sont les
# mêmes méthodes de modèle. Un scope qui manquerait ici serait une porte dérobée
# sur les pouvoirs de bâtisseur ; un refus qui ne porterait pas son code
# obligerait un agent à lire du français pour savoir quoi corriger.
class ApiBuilderStatusTest < ActionDispatch::IntegrationTest
  setup do
    @wallon = users(:two)
    @wallonie = hubs(:wallonie)
    @projet = Project.builder
    @jeton = ApiToken.create!(user: @wallon, hub: @wallonie, name: "test")
    @auth = { "Authorization" => "Bearer #{@jeton.raw_token}" }
  end

  # ── PATCH /builder/requests/:id/status ─────────────────────────────────────

  test "un jeton bâtisseur fait avancer une demande, et la ressource revient à jour" do
    demande = composer!(creator: users(:one))

    patch "/api/v1/builder/requests/#{demande.id}/status",
          params: { status: "planned", note: "On s'en occupe." }, headers: auth_batisseur
    assert_response :success

    corps = JSON.parse(response.body).dig("recording", "builder_request")
    assert_equal "planned", corps["status"]
    assert_equal "planned", demande.recordable.reload.status
    assert_equal 1, corps["status_history"].size
    assert_equal({ "from" => "new", "to" => "planned" },
                 corps["status_history"].first.slice("from", "to"))
    assert_equal "On s'en occupe.", corps["status_history"].first["note"]
  end

  test "une arête absente du graphe : 422 transition_not_allowed, avec from et to" do
    demande = composer!(creator: users(:one))

    patch "/api/v1/builder/requests/#{demande.id}/status",
          params: { status: "delivered" }, headers: auth_batisseur
    assert_response :unprocessable_content
    erreur = JSON.parse(response.body)["error"]
    assert_equal "transition_not_allowed", erreur["code"]
    assert_equal "new", erreur["from"]
    assert_equal "delivered", erreur["to"]
    assert_equal "new", demande.recordable.reload.status
  end

  test "un refus sans raison : 422 reason_required, avec le minimum attendu" do
    demande = composer!(creator: users(:one))

    patch "/api/v1/builder/requests/#{demande.id}/status",
          params: { status: "declined", reason: "non" }, headers: auth_batisseur
    assert_response :unprocessable_content
    erreur = JSON.parse(response.body)["error"]
    assert_equal "reason_required", erreur["code"]
    assert_equal BuilderRequest::DECLINED_REASON_MIN, erreur["minimum"]
  end

  test "sans le scope builder : 403, quoi qu'en dise le jeton" do
    demande = composer!(creator: users(:one))

    patch "/api/v1/builder/requests/#{demande.id}/status",
          params: { status: "planned" }, headers: @auth
    assert_response :forbidden
    assert_equal "new", demande.recordable.reload.status
  end

  test "sans jeton du tout : 401 ; hors portée : 404" do
    demande = composer!(creator: users(:one))

    patch "/api/v1/builder/requests/#{demande.id}/status", params: { status: "planned" }
    assert_response :unauthorized

    # Un recording qui n'est PAS une demande du Builder reste hors de cette
    # surface : le scope de résolution est le même que celui de l'écran.
    patch "/api/v1/builder/requests/0/status", params: { status: "planned" }, headers: auth_batisseur
    assert_response :not_found
  end

  test "une demande LIVRÉE sérialise sa date, sa révision et son histoire complète" do
    demande = composer!(creator: users(:one))
    demande.recordable.transition!(to: "planned", by: batisseur!)
    demande.recordable.transition!(to: "in_progress", by: batisseur!)

    ancien = ENV["SOURCE_COMMIT"]
    ENV["SOURCE_COMMIT"] = "deadbee"
    begin
      patch "/api/v1/builder/requests/#{demande.id}/status",
            params: { status: "delivered" }, headers: auth_batisseur
    ensure
      ancien ? ENV["SOURCE_COMMIT"] = ancien : ENV.delete("SOURCE_COMMIT")
    end
    assert_response :success

    corps = JSON.parse(response.body).dig("recording", "builder_request")
    assert_not_nil corps["delivered_at"]
    assert_equal "deadbee", corps["delivered_revision"]
    assert_equal %w[planned in_progress delivered], corps["status_history"].map { |e| e["to"] }
    assert corps["status_history"].all? { |e| e.key?("by_id") && e.key?("at") }
  end

  # ── POST /builder/requests/:id/resolution ──────────────────────────────────

  test "l'auteur confirme par l'API, sous le scope projecto" do
    demande = livrer!(creator: @wallon)

    post "/api/v1/builder/requests/#{demande.id}/resolution", params: { resolved: true }, headers: @auth
    assert_response :success
    assert_equal "confirmed", JSON.parse(response.body).dig("recording", "builder_request", "author_resolution")
    assert_not_nil demande.recordable.reload.resolved_at
  end

  test "l'auteur refuse par l'API : le mot part dans le fil et la demande rouvre" do
    demande = livrer!(creator: @wallon)

    assert_difference -> { demande.comments.count }, 1 do
      post "/api/v1/builder/requests/#{demande.id}/resolution",
           params: { resolved: false, comment: "Ça marche sur desktop, pas sur mobile." }, headers: @auth
    end
    assert_response :success
    assert_equal "considering", demande.recordable.reload.status
    assert_equal "rejected", demande.recordable.author_resolution
  end

  test "quelqu'un d'autre que l'auteur : 403 not_the_author" do
    demande = livrer!(creator: users(:one))

    post "/api/v1/builder/requests/#{demande.id}/resolution", params: { resolved: true }, headers: @auth
    assert_response :forbidden
    assert_equal "not_the_author", JSON.parse(response.body).dig("error", "code")
  end

  test "répondre à une demande qui n'est plus livrée : 422 transition_not_allowed" do
    demande = composer!(creator: @wallon)

    post "/api/v1/builder/requests/#{demande.id}/resolution", params: { resolved: true }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "transition_not_allowed", JSON.parse(response.body).dig("error", "code")
  end

  # ── GET /builder/news ──────────────────────────────────────────────────────

  test "les Nouveautés rendent le mot de livraison EN HTML, avec qui l'avait demandé" do
    demande = composer!(creator: users(:one), titre: "La recherche ignore les accents")
    demande.recordable.update_columns(status: "in_progress")
    demande.recordable.transition!(to: "delivered", by: batisseur!,
                                   note: "C'est en ligne depuis ce matin.")

    get "/api/v1/builder/news", headers: @auth
    assert_response :success
    entree = JSON.parse(response.body)["news"].first
    assert_equal demande.id, entree["recording_id"]
    assert_equal "La recherche ignore les accents", entree["title"]
    assert_includes entree["delivery_note"], "en ligne depuis ce matin"
    assert_includes entree["delivery_note"], "<", "le mot sort en HTML — B6 y joindra des images"
    assert_equal users(:one).id, entree.dig("asked_by", "id")
  end

  test "`since` ne rend que ce qui est arrivé APRÈS — c'est ce qui en fait un flux" do
    vieille = livrer!(creator: users(:one), titre: "Une vieille livraison")
    vieille.recordable.update_columns(delivered_at: 10.days.ago)
    neuve = livrer!(creator: users(:one), titre: "Une livraison de ce matin")

    get "/api/v1/builder/news", params: { since: 2.days.ago.iso8601 }, headers: @auth
    assert_response :success
    ids = JSON.parse(response.body)["news"].map { |e| e["recording_id"] }
    assert_equal [ neuve.id ], ids
  end

  test "un `since` illisible est IGNORÉ, pas refusé" do
    livrer!(creator: users(:one))

    get "/api/v1/builder/news", params: { since: "hier" }, headers: @auth
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["news"].size
  end

  # ── OpenAPI + gate ─────────────────────────────────────────────────────────

  test "les trois chemins neufs sont dans l'OpenAPI, avec leurs paramètres" do
    spec = OpenapiGenerator.call

    %w[/builder/requests/{id}/status /builder/requests/{id}/resolution /builder/news].each do |chemin|
      assert spec["paths"].key?(chemin), "#{chemin} absent de l'OpenAPI"
    end
    assert_equal BuilderRequest::STATUSES,
                 spec.dig("paths", "/builder/requests/{id}/status", "patch", "parameters").first.dig("schema", "enum")
    assert spec.dig("paths", "/builder/news", "get", "parameters").any? { |p| p["name"] == "since" }
  end

  private

  def composer!(creator:, titre: "Une demande d'agent", kind: "bug")
    Recording.compose!(bucket: @projet, creator: creator,
                       recordable: BuilderRequest.new(kind: kind), title: titre)
  end

  def livrer!(creator:, titre: "Une demande livrée")
    demande = composer!(creator: creator, titre: titre)
    demande.recordable.update_columns(status: "in_progress")
    demande.recordable.transition!(to: "delivered", by: batisseur!)
    demande
  end

  # Le bâtisseur qui LIVRE dans les fixtures : il porte le grant, il n'est pas
  # le porteur du jeton, et il n'est l'auteur d'aucune demande de ce banc.
  def batisseur!
    @batisseur ||= User.create!(email_address: "batisseur-api-statut@example.com", password: "password",
                                first_name: "Bea").tap do |user|
      InterfaceGrant.create!(user: user, interface: "builder", hub: nil)
    end
  end

  # Le jeton de BÂTISSEUR : il PORTE le scope, et son porteur a le grant. Les
  # deux sont nécessaires — `ApiToken#scope?` les intersecte à chaque appel
  # (ISC-372), si bien qu'un jeton `builder` émis sans grant est inerte.
  def auth_batisseur
    @auth_batisseur ||= begin
      grant!(@wallon, "builder", hub: @wallonie)
      jeton = ApiToken.create!(user: @wallon, hub: @wallonie, name: "bâtisseur",
                               scopes: %w[projecto builder])
      { "Authorization" => "Bearer #{jeton.raw_token}" }
    end
  end
end
