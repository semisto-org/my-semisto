require "test_helper"

# #771 — les pings vivaient UNIQUEMENT dans la barre latérale (décision Michael
# du 2026-08-20, art. 1074). Le 2026-10-05, Michael les en a sortis pour la
# Messagerie, la vue « façon Slack » où mène le bouton Pings de la My Bar. Les
# tests de la rangée de jetons sont partis avec elle (leurs équivalents vivent
# dans `messagerie_test`, `ping_unread_badge_test`, `ping_sidebar_faces_test`).
#
# Ce que ces tests gardent, et qui est plus fragile qu'il n'y paraît : retirer un
# ÉCRAN ne doit retirer ni l'API, ni la fonction. La liste, la recherche et le
# démarrage d'un ping ont déménagé — ils n'ont pas disparu.
class PingsSidebarOnlyTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @admin = users(:one)   # admin de Wallonie
    @member = users(:two)  # membre non-admin
    # Pas de fixture `three` : le troisième témoin se crée, comme dans
    # `pings_parity_web_test`. Il ne partage AUCUN projet avec @membre — c'est
    # précisément ce qui rend la règle de permission éprouvable.
    @third_party = User.create!(email_address: "tiers771@terranova.test",
                          password: "password-tiers-1234", full_name: "Tiers")
    Membership.create!(user: @third_party, hub: @hub, role: "member")
    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  # ── L'écran plein a disparu, sans laisser de trou ──────────────────────────

  test "GET /pings ne rend plus l'écran mais redirige vers la Messagerie" do
    get "/pings"
    assert_redirected_to "/app/messaging"
  end

  test "le point d'accès depuis un projet vit sur l'écran React « Personnes »" do
    project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin)
    project.project_memberships.find_or_create_by!(user: @admin)
    project.project_memberships.find_or_create_by!(user: @member)

    # L'écran v1 redirige vers React, où chaque autre membre a « Écrire à… »
    # (POST /api/v1/my/messaging/pings, couvert par api_my_messaging_*).
    get project_people_path(project)
    assert_redirected_to "/app/projects/#{project.id}/people"
  end

  # ── L'API n'est pas emportée par le retrait de l'écran ─────────────────────

  test "l'API des pings répond comme avant" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @admin, @member ])
    conv.ping_messages.create!(creator: @member, body: "Depuis l'API")
    token = ApiToken.create!(hub: @hub, user: @admin, name: "test-771")
    headers = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/pings", headers: headers
    assert_response :success
    assert_includes JSON.parse(response.body)["pings"].map { |p| p["id"] }, conv.id

    get "/api/v1/pings/#{conv.id}", headers: headers
    assert_response :success
    assert_equal "Depuis l'API", JSON.parse(response.body)["messages"].first["body"]

    assert_difference -> { PingConversation.count }, 1 do
      post "/api/v1/pings", headers: headers, params: { user_ids: [ @third_party.id ], body: "Salut" }
    end
    assert_response :created
  end

  # ── La permission tient SOUS l'API, pas seulement dans la vue ──────────────

  test "un non-admin ne peut pas pinguer quelqu'un sans projet commun, même par l'API" do
    Membership.find_or_create_by!(user: @member, hub: @hub).update_column(:role, "member")
    # @tiers ne partage aucun projet avec @membre.
    assert_not User.pingable_by(@member, @hub).exists?(@third_party.id),
      "prémisse : sans projet commun, @tiers n'est pas pingable par @membre"

    token = ApiToken.create!(hub: @hub, user: @member, name: "test-771-membre")
    assert_no_difference -> { PingConversation.count } do
      post "/api/v1/pings", headers: { "Authorization" => "Bearer #{token.raw_token}" },
           params: { user_ids: [ @third_party.id ], body: "Coucou" }
    end
    assert_response :forbidden
    assert_equal "users_not_pingable", JSON.parse(response.body).dig("error", "code")
  end

  test "un admin peut pinguer tout le hub, y compris par l'API" do
    token = ApiToken.create!(hub: @hub, user: @admin, name: "test-771-admin")
    assert_difference -> { PingConversation.count }, 1 do
      post "/api/v1/pings", headers: { "Authorization" => "Bearer #{token.raw_token}" },
           params: { user_ids: [ @third_party.id ], body: "Coucou" }
    end
    assert_response :created
  end

  test "un non-admin PEUT pinguer quelqu'un avec qui il partage un projet" do
    Membership.find_or_create_by!(user: @member, hub: @hub).update_column(:role, "member")
    project = Project.create!(hub: @hub, name: "Chantier commun", kind: "circle", creator: @admin)
    project.project_memberships.find_or_create_by!(user: @member)
    project.project_memberships.find_or_create_by!(user: @third_party)

    assert User.pingable_by(@member, @hub).exists?(@third_party.id)
    token = ApiToken.create!(hub: @hub, user: @member, name: "test-771-partage")
    assert_difference -> { PingConversation.count }, 1 do
      post "/api/v1/pings", headers: { "Authorization" => "Bearer #{token.raw_token}" },
           params: { user_ids: [ @third_party.id ], body: "On s'y met ?" }
    end
    assert_response :created
  end
end
