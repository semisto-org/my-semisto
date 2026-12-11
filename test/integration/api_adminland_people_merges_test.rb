require "test_helper"

# v2 : « Fusionner des personnes » au niveau du hub (`/app/hub/settings/people-merges`, v1
# `/adminland/people_merges/new`) et « Changer de hub » (`/app/hubs`, v1 `/hubs`). Mêmes portes que la v1 :
# admin du hub, comptes humains DU hub, un compte d'un autre hub exige un superadmin, fusion refusée en
# prise d'identité ; le choix du hub est un geste d'écran.
class ApiAdminlandPeopleMergesTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/adminland/people_merges".freeze

  setup do
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)
    sign_in_as @admin
    post switch_hub_path(@hub)
    Membership.find_by(user: @admin, hub: @hub).update!(role: "admin")
    @survivant = User.create!(email_address: "gagnante-hub@exemple.org", password: "password", full_name: "Camille Gagnante")
    @absorbe = User.create!(email_address: "doublon-hub@exemple.org", password: "password", full_name: "Camille Doublon")
    Membership.create!(user: @survivant, hub: @hub, role: "member")
    Membership.create!(user: @absorbe, hub: @hub, role: "member")
  end

  def corps = response.parsed_body
  def ecran = { "Origin" => "http://www.example.com" }

  def fusionner(**extra)
    post PATH, params: { survivor_id: @survivant.id, absorbed_id: @absorbe.id }.merge(extra), as: :json, headers: ecran
  end

  test "la liste ne cherche rien sans motif, puis trouve les humains du hub par nom ou e-mail" do
    get PATH
    assert_response :success
    assert_equal [], corps.dig("people_merges", "results")

    get PATH, params: { q: "doublon" }
    assert_response :success
    ligne = corps.dig("people_merges", "results").sole
    assert_equal @absorbe.id, ligne["id"]
    assert_equal [ { "id" => @hub.id, "name" => @hub.name } ], ligne["hubs"]
    assert_equal false, ligne["hors_portee"]
  end

  test "la liste ne nomme jamais un compte d'un autre hub, ni les autres hubs d'un compte du hub" do
    etranger = User.create!(email_address: "ailleurs-hub@exemple.org", password: "password", full_name: "Camille Ailleurs")
    Membership.create!(user: etranger, hub: @autre_hub, role: "member")
    Membership.create!(user: @absorbe, hub: @autre_hub, role: "member")

    get PATH, params: { q: "Camille" }
    ids = corps.dig("people_merges", "results").map { |r| r["id"] }
    assert_includes ids, @absorbe.id
    assert_not_includes ids, etranger.id
    ligne = corps.dig("people_merges", "results").find { |r| r["id"] == @absorbe.id }
    assert_equal [ @hub.id ], ligne["hubs"].map { |h| h["id"] }, "l'autre hub n'est pas nommé"
    assert ligne["hors_portee"], "mais le compte est signalé hors de portée d'un admin de hub"

    get PATH, params: { ids: "#{@survivant.id},#{etranger.id}" }
    assert_equal [ @survivant.id ], corps.dig("people_merges", "results").map { |r| r["id"] }
  end

  test "sans être admin du hub, 403 ; sans connexion, 401" do
    sign_out
    get PATH, params: { q: "camille" }
    assert_response :unauthorized
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    get PATH, params: { q: "camille" }
    assert_response :forbidden
    fusionner
    assert_response :forbidden
  end

  test "le récapitulatif (dry_run) nomme les deux comptes et ne touche à rien" do
    assert_no_difference -> { User.count } do
      fusionner(dry_run: true)
    end
    assert_response :success
    assert_equal @survivant.id, corps.dig("survivor", "id")
    assert_equal @absorbe.id, corps.dig("absorbed", "id")
    assert_equal @absorbe.email_address, corps.dig("absorbed", "alias_email")
    assert corps["preview"].present?
  end

  test "deux fois le même compte : 422 same_person avec son message" do
    post PATH, params: { survivor_id: @survivant.id, absorbed_id: @survivant.id }, as: :json, headers: ecran
    assert_response :unprocessable_content
    assert_equal "same_person", corps.dig("error", "code")
    assert corps.dig("error", "message").present?
  end

  test "un compte d'un autre hub exige un superadmin : 403 needs_superadmin avec son message, rien n'est fusionné" do
    Membership.create!(user: @absorbe, hub: @autre_hub, role: "member")
    assert_no_difference -> { User.count } do
      fusionner
    end
    assert_response :forbidden
    assert_equal "needs_superadmin", corps.dig("error", "code")
    assert corps.dig("error", "message").present?
  end

  test "un compte d'un autre hub, ou inconnu, est un 404" do
    etranger = User.create!(email_address: "ailleurs-404@exemple.org", password: "password", full_name: "Ève Ailleurs")
    Membership.create!(user: etranger, hub: @autre_hub, role: "member")
    post PATH, params: { survivor_id: @survivant.id, absorbed_id: etranger.id }, as: :json, headers: ecran
    assert_response :not_found
    post PATH, params: { survivor_id: @survivant.id, absorbed_id: 0 }, as: :json, headers: ecran
    assert_response :not_found
  end

  test "un admin fusionne deux comptes mono-hub" do
    absorbe_id = @absorbe.id
    assert_difference -> { User.count }, -1 do
      fusionner
    end
    assert_response :success
    assert_equal true, corps["merged"]
    assert corps["message"].present?
    assert_nil User.find_by(id: absorbe_id)
  end

  test "pendant une prise d'identité, la fusion est refusée (impersonation_refused)" do
    @admin.update!(superadmin: true)
    cible = users(:two)
    Membership.find_or_create_by!(user: cible, hub: @hub) { |m| m.role = "admin" }.update!(role: "admin")
    post "/api/v1/network/impersonations", params: { user_id: cible.id, hub_id: @hub.id }, as: :json, headers: ecran
    assert_response :created

    assert_no_difference -> { User.count } do
      fusionner
    end
    assert_response :forbidden
    assert_equal "impersonation_refused", corps.dig("error", "code")
  end

  test "Changer de hub : le choix pose le hub de la session, seulement pour un hub dont on est membre" do
    Membership.find_or_create_by!(user: @admin, hub: @autre_hub) { |m| m.role = "member" }
    put "/api/v1/my/current_hub", params: { hub_id: @autre_hub.id }, as: :json, headers: ecran
    assert_response :success
    assert_equal({ "id" => @autre_hub.id, "name" => @autre_hub.name }, corps["current_hub"])
    get "/api/v1/my/hub/reglages/categories-financieres"
    assert_response :success, "le hub de la session a changé : les écrans de hub lisent le nouveau"
  end

  test "Changer de hub : un hub dont on n'est pas membre est un 404 et ne change rien" do
    Membership.where(user: @admin, hub: @autre_hub).delete_all
    put "/api/v1/my/current_hub", params: { hub_id: @autre_hub.id }, as: :json, headers: ecran
    assert_response :not_found
    assert_equal "not_a_member", corps.dig("error", "code")
    get "/api/v1/my/hub/reglages/categories-financieres"
    assert_response :success
  end

  test "Changer de hub : un jeton Bearer n'a pas ce geste (screen_only)" do
    jeton = ApiToken.create!(user: @admin, hub: @hub, name: "test", scopes: %w[projecto])
    sign_out
    put "/api/v1/my/current_hub", params: { hub_id: @hub.id }, as: :json, headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    assert_equal "screen_only", corps.dig("error", "code")
  end

  test "Changer de hub : sans connexion, 401" do
    sign_out
    put "/api/v1/my/current_hub", params: { hub_id: @hub.id }, as: :json, headers: ecran
    assert_response :unauthorized
  end
end
