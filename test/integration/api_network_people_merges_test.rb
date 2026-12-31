require "test_helper"

# v2 : « Fusionner des personnes » au niveau du réseau (`/app/network/people-merges`).
# Geste IRRÉVERSIBLE : ce banc gèle les portes. Superadmin seulement, geste
# d'écran (jamais un jeton Bearer), refusé en prise d'identité, confirmation
# explicite côté serveur ; la mécanique est celle de la v1 (`User#merge_into!`).
class ApiNetworkPeopleMergesTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/network/people_merges".freeze

  setup do
    @hub = hubs(:wallonie)
    @superadmin = users(:one)
    @superadmin.update!(superadmin: true)
    @survivor = User.create!(email_address: "gagnante@exemple.org", password: "password", full_name: "Camille Gagnante")
    @absorbed = User.create!(email_address: "doublon@exemple.org", password: "password", full_name: "Camille Doublon")
    Membership.create!(user: @survivor, hub: @hub, role: "member")
    Membership.create!(user: @absorbed, hub: @hub, role: "member")
    Membership.create!(user: @absorbed, hub: hubs(:catalunya), role: "member")
  end

  def body = response.parsed_body
  def screen = { "Origin" => "http://www.example.com" }

  def merge_records(headers: screen, **extra)
    post PATH, params: { survivor_id: @survivor.id, absorbed_id: @absorbed.id }.merge(extra), as: :json, headers: headers
  end

  def token(user = @superadmin)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "test", scopes: %w[network projecto]).raw_token}" }
  end

  test "la recherche trouve une personne avec tous ses hubs, sans rien chercher sans motif" do
    sign_in_as @superadmin
    get PATH
    assert_response :success
    assert_equal [], body.dig("people_merges", "results")

    get PATH, params: { q: "doublon" }
    assert_response :success
    row = body.dig("people_merges", "results").sole
    assert_equal @absorbed.id, row["id"]
    assert_equal [ hubs(:catalunya).name, hubs(:wallonie).name ].sort, row["hubs"].map { |h| h["name"] }
  end

  test "dry_run rend le récapitulatif et ne change rien" do
    sign_in_as @superadmin
    assert_no_difference -> { User.count } do
      merge_records(dry_run: true)
    end
    assert_response :success
    assert body["preview"].key?("recordings")
    assert_equal @absorbed.email_address, body.dig("absorbed", "alias_email")
    assert_equal @survivor.id, body.dig("survivor", "id")
  end

  test "un superadmin fusionne deux comptes multi-hubs, après confirmation" do
    sign_in_as @superadmin
    absorbed_id = @absorbed.id
    assert_difference -> { User.count }, -1 do
      merge_records(confirmed: true)
    end
    assert_response :success
    assert_equal true, body["merged"]
    assert_not User.exists?(absorbed_id)
    assert @survivor.email_aliases.exists?(email_address: "doublon@exemple.org")
    assert Event.exists?(action: "user_merged", target: @survivor)
  end

  test "sans confirmation explicite, rien n'est fusionné" do
    sign_in_as @superadmin
    assert_no_difference -> { User.count } do
      merge_records
    end
    assert_response :unprocessable_content
    assert_equal "confirmation_required", body.dig("error", "code")
  end

  test "la même personne deux fois, ou une personne inconnue, est refusée" do
    sign_in_as @superadmin
    post PATH, params: { survivor_id: @survivor.id, absorbed_id: @survivor.id, confirmed: true }, as: :json, headers: screen
    assert_response :unprocessable_content
    assert_equal "same_person", body.dig("error", "code")

    post PATH, params: { survivor_id: @survivor.id, absorbed_id: 0, confirmed: true }, as: :json, headers: screen
    assert_response :not_found
  end

  test "un non-superadmin est refusé, même administrateur de son hub : ni recherche ni fusion" do
    admin = users(:two)
    Membership.find_or_create_by!(user: admin, hub: @hub) { |m| m.role = "admin" }.update!(role: "admin")
    sign_in_as admin
    get PATH, params: { q: "doublon" }
    assert_response :forbidden
    assert_no_difference -> { User.count } do
      merge_records(confirmed: true)
      assert_response :forbidden
      merge_records(dry_run: true)
      assert_response :forbidden
    end
    assert User.exists?(@absorbed.id)
  end

  test "un jeton Bearer, même superadmin et scopé réseau, n'a aucune prise (403 screen_only)" do
    assert_no_difference -> { User.count } do
      merge_records(confirmed: true, headers: token)
    end
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
    get PATH, params: { q: "doublon" }, headers: token
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
  end

  test "pendant une prise d'identité, la fusion est refusée (impersonation_refused)" do
    sign_in_as @superadmin
    post "/api/v1/network/impersonations", params: { user_id: users(:two).id, hub_id: @hub.id }, as: :json, headers: screen
    assert_response :created

    assert_no_difference -> { User.count } do
      merge_records(confirmed: true)
    end
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
    get PATH, params: { q: "doublon" }
    assert_equal "impersonation_refused", body.dig("error", "code")
  end

  test "une autre origine est refusée" do
    sign_in_as @superadmin
    assert_no_difference -> { User.count } do
      merge_records(confirmed: true, headers: { "Origin" => "https://pirate.example" })
    end
    assert_response :forbidden
  end
end
