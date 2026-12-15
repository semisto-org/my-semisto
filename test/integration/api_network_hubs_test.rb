require "test_helper"

# ISC-237/238/241 — API réseau superadmin. Cross-hub, scope `network` requis,
# superadmin requis, agrégats seulement (jamais le contenu d'un hub).
class ApiNetworkHubsTest < ActionDispatch::IntegrationTest
  setup do
    @super = users(:one)
    @super.update!(superadmin: true)
    @plain = users(:two) # ni superadmin
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @super, hub: nil, name: "network", scopes: [ "network" ])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    User.nova # existe déjà en prod (seed) — isole le delta d'users au seul admin provisionné
  end

  test "a superadmin network token lists hubs with aggregate stats" do
    get "/api/v1/hubs", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)
    assert body["hubs"].any?
    stats = body["hubs"].first["stats"]
    assert_equal %w[active_members active_projects nova_tokens recordings_last_30d storage_bytes].sort,
                 stats.keys.sort
  end

  test "a network token belonging to a non-superadmin is forbidden" do
    token = ApiToken.create!(user: @plain, hub: nil, name: "np", scopes: [ "network" ])
    get "/api/v1/hubs", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  test "a token without the network scope is refused by the scope gate" do
    token = ApiToken.create!(user: @super, hub: nil, name: "planto", scopes: [ "planto" ])
    get "/api/v1/hubs", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "a superadmin provisions a hub through the network API" do
    assert_difference([ "Hub.count", "User.count" ], 1) do
      post "/api/v1/hubs", headers: @auth, params: { hub: {
        name: "Semisto Andalucia", slug: "semisto-andalucia", default_locale: "es",
        country: "ES", currency: "EUR", admin_email: "and-admin@example.com", admin_name: "Rosa"
      } }
    end
    assert_response :created
    hub = Hub.find_by!(slug: "semisto-andalucia")
    assert_equal "hq", hub.hq_project.kind
    assert_equal Pole::CANONICAL_KEYS.size, hub.poles.count
  end

  test "a superadmin updates a hub's config (not its content)" do
    put "/api/v1/hubs/#{@hub.id}", headers: @auth, params: { hub: { currency: "CHF" } }
    assert_response :success
    assert_equal "CHF", @hub.reload.currency
  end

  test "the network API never exposes a hub's content (aggregates only)" do
    project = Project.create!(hub: @hub, name: "P", kind: "circle", creator: @super)
    Recording.compose!(bucket: project, creator: @super, recordable: MessageBoard.new, title: "SECRETRECORDINGTITLE")
    Contact.create!(hub: @hub, kind: "person", first_name: "SECRETCONTACTNAME")

    get "/api/v1/hubs/#{@hub.id}", headers: @auth
    assert_response :success
    assert_no_match(/SECRETRECORDINGTITLE/, response.body)
    assert_no_match(/SECRETCONTACTNAME/, response.body)

    get "/api/v1/hubs", headers: @auth
    assert_no_match(/SECRETRECORDINGTITLE/, response.body)
    assert_no_match(/SECRETCONTACTNAME/, response.body)
  end

  test "the OpenAPI spec advertises the hubs endpoints and Hub schema" do
    get "/api/v1/openapi"
    assert_response :success
    spec = JSON.parse(response.body)
    assert spec.dig("paths", "/hubs", "get")
    assert spec.dig("paths", "/hubs", "post")
    assert spec.dig("components", "schemas", "Hub")
    assert spec.dig("components", "schemas", "HubStats")
  end

  # Supprimer un hub est un geste d'écran : un jeton, même superadmin et scopé
  # `network`, ne supprime jamais un hub. Créer et modifier restent des gestes
  # d'API (ISC-237/238, prouvés plus haut).
  test "a Bearer token never deletes a hub: 403 screen_only, the hub stays" do
    hub, = Hub.provision!(name: "Semisto Jetable", admin_email: "jetable@exemple.org")
    assert_no_difference "Hub.count" do
      delete "/api/v1/hubs/#{hub.id}", headers: @auth
    end
    assert_response :forbidden
    assert_equal "screen_only", JSON.parse(response.body).dig("error", "code")
    assert Hub.exists?(hub.id)
  end

  # Un hub qui porte encore de la monnaie (une règle Semos : `restrict_with_error`)
  # ne se supprime pas, et le refus se dit au lieu d'une erreur 500. Rien ne part
  # avec lui : la transaction est annulée (adhésions, structure par défaut).
  test "a hub that cannot be deleted says so: 422 hub_not_destroyable with the reasons" do
    hub, = Hub.provision!(name: "Semisto Retenu", admin_email: "retenu@exemple.org")
    SemosPolicy.create!(SemosPolicy::RATIFIED_2026_09_20.merge(hub: hub, effective_from: Date.current))
    sign_in_as @super
    assert_no_difference [ "Hub.count", "Structure.count", "MemberEnrollment.count" ] do
      delete "/api/v1/hubs/#{hub.id}", headers: { "Origin" => "http://www.example.com" }
    end
    assert_response :unprocessable_content
    body = JSON.parse(response.body)
    assert_equal "hub_not_destroyable", body.dig("error", "code")
    assert body.dig("error", "errors").any?
    assert Hub.exists?(hub.id)
  end

  # Un hub provisionné, sans autre personne que son admin initial (et Nova), se
  # supprime avec sa structure par défaut et l'adhésion de cet admin (l'adhésion
  # se détruit avant la structure qu'elle référence).
  test "a freshly provisioned hub is deleted with its default structure and enrollments" do
    hub, admin = Hub.provision!(name: "Semisto Éphémère", admin_email: "ephemere@exemple.org")
    MemberEnrollment.ensure_for!(admin.member, hub.id) if admin.member
    assert Structure.exists?(hub_id: hub.id)
    sign_in_as @super
    assert_difference "Hub.count", -1 do
      delete "/api/v1/hubs/#{hub.id}", headers: { "Origin" => "http://www.example.com" }
    end
    assert_response :no_content
    assert_not Structure.exists?(hub_id: hub.id)
    assert_not MemberEnrollment.exists?(hub_id: hub.id)
  end

  # Un hub qui a encore des membres ne se supprime pas (Michael, 2026-12-15) :
  # un membre de l'association suffit, et rien ne part avec le refus.
  test "a hub with a member is refused: 422 hub_not_destroyable, nothing leaves" do
    hub, = Hub.provision!(name: "Semisto Habité", admin_email: "habite@exemple.org")
    membre = Member.create!(email: "habite.membre@exemple.org", name: "Héloïse Habitée", locale: "fr")
    MemberEnrollment.create!(member: membre, hub: hub, status: "active", joined_on: Date.current)
    sign_in_as @super
    assert_no_difference [ "Hub.count", "Structure.count", "MemberEnrollment.count", "Membership.count" ] do
      delete "/api/v1/hubs/#{hub.id}", headers: { "Origin" => "http://www.example.com" }
    end
    assert_response :unprocessable_content
    body = JSON.parse(response.body)
    assert_equal "hub_not_destroyable", body.dig("error", "code")
    assert_includes body.dig("error", "errors"), "Ce hub a encore des membres : retire-les d'abord (équipe et adhésions) avant de le supprimer."
  end

  # Une deuxième personne dans l'équipe suffit aussi, même sans adhésion.
  test "a hub with a second team member is refused" do
    hub, = Hub.provision!(name: "Semisto Équipé", admin_email: "equipe@exemple.org")
    autre = User.create!(email_address: "equipe.deux@exemple.org", password: SecureRandom.hex(16), kind: "human", full_name: "Elio Équipier")
    hub.memberships.create!(user: autre, role: "member")
    sign_in_as @super
    assert_no_difference "Hub.count" do
      delete "/api/v1/hubs/#{hub.id}", headers: { "Origin" => "http://www.example.com" }
    end
    assert_response :unprocessable_content
  end
end
