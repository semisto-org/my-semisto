require "test_helper"

# v2, la visite d'accueil d'une nouvelle personne (GET /api/v1/my/welcome),
# jumelle de `WelcomeController#projects` et `#discover` de la v1 : ses projets,
# Nova, les outils d'un projet, les réunions du hub. Personnes fictives.
class ApiMyWelcomeTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @elle = membre("elle@exemple.org", "Léa Exemple")
  end

  def body = JSON.parse(response.body)

  def membre(email, name)
    User.create!(email_address: email, full_name: name, password: SecureRandom.hex(16)).tap do |u|
      Membership.create!(user: u, hub: @hub, role: "member")
    end
  end

  test "éteint, la visite n'existe pas : 404 plat" do
    sign_in_as @elle
    get "/api/v1/my/welcome"
    assert_response :not_found
    assert_equal "not_found", body.dig("error", "code")
  end

  test "sans connexion : 401" do
    WelcomeScreen.store!(@hub, true)
    get "/api/v1/my/welcome"
    assert_response :unauthorized
  end

  test "allumé, la personne voit SES projets, les savoirs de Nova, les outils et les réunions du hub" do
    WelcomeScreen.store!(@hub, true)
    project = Project.create!(hub: @hub, name: "Jardin des Fraises", kind: "circle", creator: @admin, access: "invite_only")
    ProjectMembership.create!(project: project, user: @elle)
    cache = Project.create!(hub: @hub, name: "Projet fermé", kind: "circle", creator: @admin, access: "invite_only")
    NovaSkill.create!(hub: @hub, title: "Reconnaître un noyer", kind: NovaSkill::SAVOIR, body: "<p>Un savoir.</p>", enabled: true)
    @hub.meeting_types.create!(name: "Semisto Day")

    sign_in_as @elle
    get "/api/v1/my/welcome"
    assert_response :success
    w = body["my_welcome"]
    assert_equal [ @elle.id, "Léa Exemple" ], w["person"].values_at("id", "name")
    names = w["projects"].map { |p| p["name"] }
    assert_includes names, "Jardin des Fraises"
    assert_not_includes names, cache.name
    assert_equal w["projects"].size, w.dig("nova", "projects_count")
    assert_includes w.dig("nova", "skills"), "Reconnaître un noyer"
    assert_includes w["meeting_types"].map { |t| t["name"] }, "Semisto Day"
    assert w["tools"].key?("items")
  end

  test "la salutation est le premier mot du nom affiché, comme la v1" do
    WelcomeScreen.store!(@hub, true)
    sign_in_as @elle
    get "/api/v1/my/welcome"
    assert_equal "Léa", body.dig("my_welcome", "person", "first_name")

    double = membre("jean.pierre@exemple.org", "Jean Pierre Exemple")
    double.update!(first_name: "Jean Pierre")
    sign_in_as double
    get "/api/v1/my/welcome"
    assert_equal "Jean", body.dig("my_welcome", "person", "first_name")
  end

  test "un autre hub n'allume rien pour moi" do
    WelcomeScreen.store!(hubs(:catalunya), true)
    sign_in_as @elle
    get "/api/v1/my/welcome"
    assert_response :not_found
  end
end
