require "test_helper"

# v2 : « Fusionner des personnes » au niveau du hub (`/app/hub/settings/people-merges`, v1
# `/adminland/people_merges/new`) et « Changer de hub » (`/app/hubs`, v1 `/hubs`). Mêmes portes que la v1 :
# admin du hub, comptes humains DU hub, un compte d'un autre hub exige un superadmin, fusion refusée en
# prise d'identité ; le choix du hub est un geste d'écran.
class ApiAdminlandPeopleMergesTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/adminland/people_merges".freeze

  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @admin = users(:one)
    sign_in_as @admin
    post switch_hub_path(@hub)
    Membership.find_by(user: @admin, hub: @hub).update!(role: "admin")
    @survivor = User.create!(email_address: "gagnante-hub@exemple.org", password: "password", full_name: "Camille Gagnante")
    @absorbed = User.create!(email_address: "doublon-hub@exemple.org", password: "password", full_name: "Camille Doublon")
    Membership.create!(user: @survivor, hub: @hub, role: "member")
    Membership.create!(user: @absorbed, hub: @hub, role: "member")
  end

  def body = response.parsed_body
  def screen = { "Origin" => "http://www.example.com" }

  def merge_records(**extra)
    post PATH, params: { survivor_id: @survivor.id, absorbed_id: @absorbed.id }.merge(extra), as: :json, headers: screen
  end

  test "la liste ne cherche rien sans motif, puis trouve les humains du hub par nom ou e-mail" do
    get PATH
    assert_response :success
    assert_equal [], body.dig("people_merges", "results")

    get PATH, params: { q: "doublon" }
    assert_response :success
    row = body.dig("people_merges", "results").sole
    assert_equal @absorbed.id, row["id"]
    assert_equal [ { "id" => @hub.id, "name" => @hub.name } ], row["hubs"]
    assert_equal false, row["out_of_reach"]
  end

  test "la liste ne nomme jamais un compte d'un autre hub, ni les autres hubs d'un compte du hub" do
    foreign = User.create!(email_address: "ailleurs-hub@exemple.org", password: "password", full_name: "Camille Ailleurs")
    Membership.create!(user: foreign, hub: @other_hub, role: "member")
    Membership.create!(user: @absorbed, hub: @other_hub, role: "member")

    get PATH, params: { q: "Camille" }
    ids = body.dig("people_merges", "results").map { |r| r["id"] }
    assert_includes ids, @absorbed.id
    assert_not_includes ids, foreign.id
    row = body.dig("people_merges", "results").find { |r| r["id"] == @absorbed.id }
    assert_equal [ @hub.id ], row["hubs"].map { |h| h["id"] }, "l'autre hub n'est pas nommé"
    assert row["out_of_reach"], "mais le compte est signalé hors de portée d'un admin de hub"

    get PATH, params: { ids: "#{@survivor.id},#{foreign.id}" }
    assert_equal [ @survivor.id ], body.dig("people_merges", "results").map { |r| r["id"] }
  end

  test "sans être admin du hub, 403 ; sans connexion, 401" do
    sign_out
    get PATH, params: { q: "camille" }
    assert_response :unauthorized
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    get PATH, params: { q: "camille" }
    assert_response :forbidden
    merge_records
    assert_response :forbidden
  end

  test "le récapitulatif (dry_run) nomme les deux comptes et ne touche à rien" do
    assert_no_difference -> { User.count } do
      merge_records(dry_run: true)
    end
    assert_response :success
    assert_equal @survivor.id, body.dig("survivor", "id")
    assert_equal @absorbed.id, body.dig("absorbed", "id")
    assert_equal @absorbed.email_address, body.dig("absorbed", "alias_email")
    assert body["preview"].present?
  end

  test "deux fois le même compte : 422 same_person avec son message" do
    post PATH, params: { survivor_id: @survivor.id, absorbed_id: @survivor.id }, as: :json, headers: screen
    assert_response :unprocessable_content
    assert_equal "same_person", body.dig("error", "code")
    assert body.dig("error", "message").present?
  end

  test "un compte d'un autre hub exige un superadmin : 403 needs_superadmin avec son message, rien n'est fusionné" do
    Membership.create!(user: @absorbed, hub: @other_hub, role: "member")
    assert_no_difference -> { User.count } do
      merge_records
    end
    assert_response :forbidden
    assert_equal "needs_superadmin", body.dig("error", "code")
    assert body.dig("error", "message").present?
  end

  test "un compte d'un autre hub, ou inconnu, est un 404" do
    foreign = User.create!(email_address: "ailleurs-404@exemple.org", password: "password", full_name: "Ève Ailleurs")
    Membership.create!(user: foreign, hub: @other_hub, role: "member")
    post PATH, params: { survivor_id: @survivor.id, absorbed_id: foreign.id }, as: :json, headers: screen
    assert_response :not_found
    post PATH, params: { survivor_id: @survivor.id, absorbed_id: 0 }, as: :json, headers: screen
    assert_response :not_found
  end

  test "un admin fusionne deux comptes mono-hub" do
    absorbed_id = @absorbed.id
    assert_difference -> { User.count }, -1 do
      merge_records
    end
    assert_response :success
    assert_equal true, body["merged"]
    assert body["message"].present?
    assert_nil User.find_by(id: absorbed_id)
  end

  test "pendant une prise d'identité, la fusion est refusée (impersonation_refused)" do
    @admin.update!(superadmin: true)
    target = users(:two)
    Membership.find_or_create_by!(user: target, hub: @hub) { |m| m.role = "admin" }.update!(role: "admin")
    post "/api/v1/network/impersonations", params: { user_id: target.id, hub_id: @hub.id }, as: :json, headers: screen
    assert_response :created

    assert_no_difference -> { User.count } do
      merge_records
    end
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
  end

  test "Changer de hub : le choix pose le hub de la session, seulement pour un hub dont on est membre" do
    Membership.find_or_create_by!(user: @admin, hub: @other_hub) { |m| m.role = "member" }
    put "/api/v1/my/current_hub", params: { hub_id: @other_hub.id }, as: :json, headers: screen
    assert_response :success
    assert_equal({ "id" => @other_hub.id, "name" => @other_hub.name }, body["current_hub"])
    get "/api/v1/my/hub/settings/finance-categories"
    assert_response :success, "le hub de la session a changé : les écrans de hub lisent le nouveau"
  end

  test "Changer de hub : un hub dont on n'est pas membre est un 404 et ne change rien" do
    Membership.where(user: @admin, hub: @other_hub).delete_all
    put "/api/v1/my/current_hub", params: { hub_id: @other_hub.id }, as: :json, headers: screen
    assert_response :not_found
    assert_equal "not_a_member", body.dig("error", "code")
    get "/api/v1/my/hub/settings/finance-categories"
    assert_response :success
  end

  test "Changer de hub : un jeton Bearer n'a pas ce geste (screen_only)" do
    token = ApiToken.create!(user: @admin, hub: @hub, name: "test", scopes: %w[projecto])
    sign_out
    put "/api/v1/my/current_hub", params: { hub_id: @hub.id }, as: :json, headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
  end

  test "Changer de hub : sans connexion, 401" do
    sign_out
    put "/api/v1/my/current_hub", params: { hub_id: @hub.id }, as: :json, headers: screen
    assert_response :unauthorized
  end
end
