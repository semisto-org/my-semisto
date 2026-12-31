require "test_helper"

# Refonte, étape 2 (Michael, 2026-10-15) — LA CONNEXION UNIQUE entre Terranova
# et My Semisto. Une session de l'app ouvre le portail par un pont qui vérifie
# avec l'authentification de l'app ; les deux se quittent ensemble.
class MySemistoBridgeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @member = @user.member
  end

  test "une personne connectée à Terranova entre dans My Semisto sans se reconnecter" do
    sign_in_as @user
    get "/my"
    assert_redirected_to "/my/from-app?retour=%2Fmy"

    follow_redirect!
    assert_redirected_to "/my"
    assert cookies[:my_semisto_session].present?, "le pont ouvre la session du portail"

    follow_redirect!
    assert_redirected_to "/app" # l'accueil du portail est l'écran React, par la session du portail

    get "/my/profile", params: { ancienne: 1 } # une page v1 encore servie : la barre dit qui est connecté
    assert_response :success
    assert_select "[data-testid=cadre-identity] .my-identity-name", text: @member.name
  end

  test "le pont ramène là où l'on allait, jamais hors du portail" do
    sign_in_as @user
    get "/my/from-app", params: { retour: "/my/directory" }
    assert_redirected_to "/my/directory"

    get "/my/from-app", params: { retour: "//evil.example/my" }
    assert_redirected_to "/my"
    get "/my/from-app", params: { retour: "/projects" }
    assert_redirected_to "/my"
  end

  test "sans session de l'app, le pont demande la connexion à Terranova" do
    get "/my/from-app"
    assert_redirected_to new_session_path
    assert cookies[:my_semisto_session].blank?
  end

  test "un compte sans adhésion n'a pas d'espace : le pont le dit, sans ouvrir le portail" do
    @member.member_enrollments.destroy_all
    sign_in_as @user
    get "/my/from-app"
    assert_redirected_to root_path
    assert_equal I18n.t("my_semisto.bridge.not_reachable"), flash[:alert]
    assert cookies[:my_semisto_session].blank?
  end

  test "une prise d'identité dans l'app reste une prise d'identité dans le portail" do
    superadmin = users(:one)
    superadmin.update!(superadmin: true)
    target = users(:two)
    sign_in_as superadmin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }

    get "/my/from-app"
    assert_redirected_to "/my"
    assert cookies[:my_semisto_impersonation].present?, "marquée comme prise d'identité"
    follow_redirect!
    # Interface unique : l'accueil renvoie vers l'app, où la session d'équipe est
    # déjà celle de la cible (prise d'identité d'équipe, avec son bandeau).
    assert_redirected_to "/app"
    assert_nil target.member.reload.last_seen_at, "aucune visite fabriquée au nom de la cible"
  end

  test "quitter Terranova ferme aussi My Semisto" do
    sign_in_as @user
    get "/my/from-app"
    assert cookies[:my_semisto_session].present?

    delete session_path
    assert cookies[:my_semisto_session].blank?, "une seule connexion, une seule déconnexion"
  end

  test "la barre mène de l'app à My Semisto et retour" do
    sign_in_as @user
    post switch_hub_path(@hub)
    get root_path(ancienne: 1)
    # 2026-10-28 — l'interrupteur « Membre / Hub » fait le passage.
    assert_select "[data-testid=cadre] [data-testid=cadre-interrupteur-membre][href=?]", "/my"

    get "/my/from-app", params: { retour: "/my/profile?ancienne=1" }
    follow_redirect!
    assert_select "[data-testid=cadre] [data-testid=cadre-interrupteur-hub][href=?]", "/"
  end

  test "un membre sans compte Terranova ne voit pas le passage vers Terranova" do
    member = Member.create!(email: "sans-compte@example.com", name: "Sans Compte", locale: "fr")
    MemberEnrollment.create!(member: member, hub: @hub, status: "active")
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
    get "/my/profile", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=my-to-terranova]", 0
  end
end
