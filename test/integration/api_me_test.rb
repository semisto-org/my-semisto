require "test_helper"

# ISC-378 — `GET /api/v1/me` : l'identité du porteur, ses hubs, ses grants et
# les scopes EFFECTIFS du jeton (portés ∩ droits réels, la matière d'ISC-372).
class ApiMeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "cli", scopes: %w[projecto administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
  end

  test "requires a valid token" do
    get "/api/v1/me"
    assert_response :unauthorized
  end

  test "renders identity, hubs with roles, and the current hub" do
    get "/api/v1/me", headers: @auth
    assert_response :success
    me = JSON.parse(response.body)["me"]
    assert_equal @user.id, me["id"]
    assert_equal @user.display_name, me["name"]
    assert_equal @hub.id, me.dig("current_hub", "id")
    roles = me["hubs"].to_h { |h| [ h["id"], h["role"] ] }
    assert_includes Membership::ROLES, roles[@hub.id]
    assert_nil me["avatar_url"]
  end

  test "avatar_url follows the uploaded Compte photo, null without one" do
    get "/api/v1/me", headers: @auth
    assert_nil JSON.parse(response.body).dig("me", "avatar_url")

    @user.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    get "/api/v1/me", headers: @auth
    assert_match %r{\A/rails/active_storage/}, JSON.parse(response.body).dig("me", "avatar_url")
  end

  test "la teinte de fond : sa clé, sa couleur et la palette fermée de la goutte" do
    get "/api/v1/me", headers: @auth
    me = JSON.parse(response.body)["me"]
    assert_nil me["teinte"]
    assert_nil me["teinte_couleur"]
    assert_equal User::BACKGROUND_TINT_KEYS, me["teintes"].map { _1["cle"] }
    assert_equal "Mousse", me["teintes"].find { _1["cle"] == "mousse" }["nom"]

    @user.update!(background_tint: "mousse")
    get "/api/v1/me", headers: @auth
    me = JSON.parse(response.body)["me"]
    assert_equal "mousse", me["teinte"]
    assert_equal User::BACKGROUND_TINTS["mousse"], me["teinte_couleur"]
  end

  test "active_member follows the open membership in the current hub" do
    get "/api/v1/me", headers: @auth
    assert_equal true, JSON.parse(response.body).dig("me", "active_member")

    @user.member.member_enrollments.update_all(left_on: 1.day.ago.to_date)
    get "/api/v1/me", headers: @auth
    assert_equal false, JSON.parse(response.body).dig("me", "active_member")
  end

  test "espace_membre follows the v1 « Membre / Hub » switch: a way into the member portal" do
    get "/api/v1/me", headers: @auth
    assert_equal @user.member.portal_reachable?, JSON.parse(response.body).dig("me", "espace_membre")
    assert JSON.parse(response.body).dig("me", "espace_membre"), "users(:one) est membre de l'association"
    assert_equal true, JSON.parse(response.body).dig("me", "asbl_member")

    @user.member.member_enrollments.destroy_all
    get "/api/v1/me", headers: @auth
    assert_equal false, JSON.parse(response.body).dig("me", "espace_membre")
    assert_equal false, JSON.parse(response.body).dig("me", "asbl_member")

    @user.update_columns(member_id: nil)
    get "/api/v1/me", headers: @auth
    assert_equal false, JSON.parse(response.body).dig("me", "espace_membre")
  end

  test "espace_formateur follows the v1 menu entry: an association member who leads an Academy activity" do
    get "/api/v1/me", headers: @auth
    assert_equal false, JSON.parse(response.body).dig("me", "espace_formateur")

    activity = Project.create!(hub: @hub, name: "Taille fruitière", kind: "academy", creator: @user, academy_status: "confirmed",
                               starts_on: Date.current + 7, ends_on: Date.current + 7)
    activity.update!(facilitator_ids: [ Contact.pour_utilisateur!(@hub, @user).id ])
    get "/api/v1/me", headers: @auth
    assert_equal true, JSON.parse(response.body).dig("me", "espace_formateur")

    @user.member.member_enrollments.destroy_all
    get "/api/v1/me", headers: @auth
    assert_equal false, JSON.parse(response.body).dig("me", "espace_formateur")
  end

  test "espace_experience follows the v1 menu entry: an invited Semisto Experience trainer" do
    get "/api/v1/me", headers: @auth
    assert_equal false, JSON.parse(response.body).dig("me", "espace_experience")

    contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: @user.member.email)
    ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    get "/api/v1/me", headers: @auth
    assert_equal true, JSON.parse(response.body).dig("me", "espace_experience")
  end

  test "effective scopes are carried ∩ real rights — a scope without grant is absent" do
    get "/api/v1/me", headers: @auth
    me = JSON.parse(response.body)["me"]
    assert_includes me.dig("token", "scopes_carried"), "administratio"
    unless InterfaceGrant.exists?(user: @user, hub: @hub, interface: "administratio")
      assert_not_includes me.dig("token", "effective_scopes"), "administratio",
        "un scope porté sans grant réel ne doit jamais apparaître effectif"
    end
    assert_includes me.dig("token", "effective_scopes"), "projecto"
  end

  test "X-Hub-Id switches the current hub when the bearer is a member there" do
    other = hubs(:catalunya)
    Membership.find_or_create_by!(user: @user, hub: other) { |m| m.role = "member" }
    get "/api/v1/me", headers: @auth.merge("X-Hub-Id" => other.id.to_s)
    assert_equal other.id, JSON.parse(response.body)["me"].dig("current_hub", "id")
  end
end
