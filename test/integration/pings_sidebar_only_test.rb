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
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)   # admin de Wallonie
    @membre = users(:two)  # membre non-admin
    # Pas de fixture `three` : le troisième témoin se crée, comme dans
    # `pings_parity_web_test`. Il ne partage AUCUN projet avec @membre — c'est
    # précisément ce qui rend la règle de permission éprouvable.
    @tiers = User.create!(email_address: "tiers771@terranova.test",
                          password: "password-tiers-1234", full_name: "Tiers")
    Membership.create!(user: @tiers, hub: @hub, role: "member")
    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  test "aucune conversation d'un autre hub ne paraît dans la Messagerie" do
    etranger = User.create!(email_address: "cat771@terranova.test", password: "password-cat-1234", full_name: "Cat")
    Membership.create!(user: etranger, hub: @autre_hub, role: "member")
    Membership.find_or_create_by!(user: @admin, hub: @autre_hub).update!(role: "admin")
    ailleurs = PingConversation.one_on_one(hub: @autre_hub, users: [ @admin, etranger ])
    ici = PingConversation.one_on_one(hub: @hub, users: [ @admin, @membre ])

    get messagerie_path
    assert_select "[data-testid=messagerie-direct]", 1
    assert_select "[data-testid=messagerie-direct][href=?]", messagerie_ping_path(ici), 1
    assert_select "[data-testid=messagerie-direct][href=?]", messagerie_ping_path(ailleurs), 0
  end

  # ── L'écran plein a disparu, sans laisser de trou ──────────────────────────

  test "GET /pings ne rend plus l'écran mais redirige vers la Messagerie" do
    get pings_path
    assert_redirected_to messagerie_path
    follow_redirect!
    assert_response :success, "l'ancienne URL ne laisse pas un 404 nu"
  end

  test "la My Bar mène à la Messagerie" do
    get root_path
    assert_select "a[data-testid=my-bar-pings][href=?]", messagerie_path(nouveau: 1), 1
    assert_select "[data-testid=my-bar-pings][aria-label=?]", I18n.t("ui.pings_2")
  end

  test "la conversation garde son écran" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @admin, @membre ])
    conv.ping_messages.create!(creator: @membre, body: "Bonjour")

    get ping_path(conv)
    assert_response :success
    assert_match "Bonjour", response.body

    get files_ping_path(conv)
    assert_response :success
  end

  test "démarrer un ping depuis la barre ne passe par aucun écran" do
    assert_difference -> { PingConversation.count }, 1 do
      post pings_path(from: "sidebar"), params: { user_ids: [ @membre.id ] }
    end
    conv = PingConversation.order(:id).last
    # La suite est le PANNEAU de conversation (rendu dans le frame de la barre),
    # pas l'écran plein : c'est `quick_reply`, pas `ping_path`.
    assert_redirected_to quick_reply_ping_path(conv)
    follow_redirect!
    assert_response :success
    assert_select "turbo-frame#ping_quick_reply, [data-testid=ping-quick-reply]", { minimum: 1 }
  end

  test "un ping de groupe se crée depuis la barre" do
    assert_difference -> { PingConversation.count }, 1 do
      post pings_path(from: "sidebar"), params: { user_ids: [ @membre.id, @tiers.id ], name: "Équipe verger" }
    end
    conv = PingConversation.order(:id).last
    assert_equal "Équipe verger", conv.name
    assert conv.group?
  end

  test "le point d'accès depuis un projet est toujours là" do
    projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin)
    projet.project_memberships.find_or_create_by!(user: @admin)
    projet.project_memberships.find_or_create_by!(user: @membre)

    get project_people_path(projet)
    assert_response :success
    assert_select "[data-testid=ping-from-project]", { minimum: 1 }
    assert_match I18n.t("ui.ping_person", name: @membre.display_name), response.body
  end

  # ── L'API n'est pas emportée par le retrait de l'écran ─────────────────────

  test "l'API des pings répond comme avant" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @admin, @membre ])
    conv.ping_messages.create!(creator: @membre, body: "Depuis l'API")
    token = ApiToken.create!(hub: @hub, user: @admin, name: "test-771")
    entetes = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/pings", headers: entetes
    assert_response :success
    assert_includes JSON.parse(response.body)["pings"].map { |p| p["id"] }, conv.id

    get "/api/v1/pings/#{conv.id}", headers: entetes
    assert_response :success
    assert_equal "Depuis l'API", JSON.parse(response.body)["messages"].first["body"]

    assert_difference -> { PingConversation.count }, 1 do
      post "/api/v1/pings", headers: entetes, params: { user_ids: [ @tiers.id ], body: "Salut" }
    end
    assert_response :created
  end

  # ── La permission tient SOUS l'API, pas seulement dans la vue ──────────────

  test "un non-admin ne peut pas pinguer quelqu'un sans projet commun, même par l'API" do
    Membership.find_or_create_by!(user: @membre, hub: @hub).update_column(:role, "member")
    # @tiers ne partage aucun projet avec @membre.
    assert_not User.pingable_by(@membre, @hub).exists?(@tiers.id),
      "prémisse : sans projet commun, @tiers n'est pas pingable par @membre"

    token = ApiToken.create!(hub: @hub, user: @membre, name: "test-771-membre")
    assert_no_difference -> { PingConversation.count } do
      post "/api/v1/pings", headers: { "Authorization" => "Bearer #{token.raw_token}" },
           params: { user_ids: [ @tiers.id ], body: "Coucou" }
    end
    assert_response :forbidden
    assert_equal "users_not_pingable", JSON.parse(response.body).dig("error", "code")
  end

  test "un admin peut pinguer tout le hub, y compris par l'API" do
    token = ApiToken.create!(hub: @hub, user: @admin, name: "test-771-admin")
    assert_difference -> { PingConversation.count }, 1 do
      post "/api/v1/pings", headers: { "Authorization" => "Bearer #{token.raw_token}" },
           params: { user_ids: [ @tiers.id ], body: "Coucou" }
    end
    assert_response :created
  end

  test "un non-admin PEUT pinguer quelqu'un avec qui il partage un projet" do
    Membership.find_or_create_by!(user: @membre, hub: @hub).update_column(:role, "member")
    projet = Project.create!(hub: @hub, name: "Chantier commun", kind: "circle", creator: @admin)
    projet.project_memberships.find_or_create_by!(user: @membre)
    projet.project_memberships.find_or_create_by!(user: @tiers)

    assert User.pingable_by(@membre, @hub).exists?(@tiers.id)
    token = ApiToken.create!(hub: @hub, user: @membre, name: "test-771-partage")
    assert_difference -> { PingConversation.count }, 1 do
      post "/api/v1/pings", headers: { "Authorization" => "Bearer #{token.raw_token}" },
           params: { user_ids: [ @tiers.id ], body: "On s'y met ?" }
    end
    assert_response :created
  end

  # La règle est écrite UNE fois : l'écran et l'API lisent la même.
  test "l'écran et l'API lisent la même règle" do
    Membership.find_or_create_by!(user: @membre, hub: @hub).update_column(:role, "member")
    sign_in_as @membre
    post switch_hub_path(@hub)

    get composer_pings_path
    proposes = css_select("input[name='user_ids[]']").map { |i| i["value"].to_i }.sort
    autorises = User.pingable_by(@membre, @hub).pluck(:id).sort
    assert_equal autorises, proposes,
      "le sélecteur propose exactement ce que le modèle autorise — sinon l'un des deux ment"
  end
end
