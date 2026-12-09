require "test_helper"

# v2 : L'APP REACT ACCEPTE LA SESSION DU PORTAIL (décision de Michael, 2026-12-09).
#
# Une personne entrée par le lien magique de My Semisto (cookie signé
# `my_semisto_session`, parfois sans `User`) ouvre /app et l'API sous une session
# « membre seulement ». Ce que ce banc gèle :
# - elle lit et agit dans l'espace membre (me, accueil, adhésion, marché, Hero du
#   mois…), avec les droits du portail v1, jamais plus ;
# - TOUTE autre API répond 403 `member_session_only` (le défaut est le refus),
#   lecture comme écriture, et sans jamais lire un `User` ;
# - elle n'élève jamais une fiche en `User`, même quand la fiche en a un ;
# - une session d'équipe valide gagne sur le cookie du portail ;
# - la prise d'identité du portail est en lecture seule (`impersonation_refused`) ;
# - la porte est relue à chaque requête (adhésion retirée, cookie expiré,
#   déconnexion) ; une écriture exige la même origine ; l'hôte est borné aux
#   adhésions de la fiche.
# Personnes fictives.
class ApiMemberSessionTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  # Des routes d'équipe, de familles différentes : projets, compta, tâches,
  # conversations, personnes, réglages du hub.
  ROUTES_D_EQUIPE = %w[
    /api/v1/projects /api/v1/administratio/journal /api/v1/my/tasks /api/v1/pings
    /api/v1/recordings /api/v1/my/projects /api/v1/hubs /api/v1/my/administratif/journal
  ].freeze

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 12, 3, 10, 0)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @membre = Member.create!(email: "camille.portail@exemple.org", name: "Camille Portail", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: @membre, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
  end

  teardown do
    travel_back
    MySemisto::AuthThrottle.reset!
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def entrer_par_le_portail(membre = @membre)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(membre) }
    assert cookies[:my_semisto_session].present?, "le lien magique pose le cookie du portail"
  end

  def entrer_par_prise_d_identite(membre = @membre)
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(membre) }
    assert cookies[:my_semisto_impersonation].present?
  end

  # ── Qui je suis ────────────────────────────────────────────────────────────
  test "une session du portail seule se reconnaît : fiche, aucun hub d'équipe, aucun droit" do
    assert_nil @membre.user
    entrer_par_le_portail
    get "/api/v1/me"
    assert_response :success
    me = json["me"]
    assert_equal "member_only", me["session_kind"]
    assert_equal "Camille Portail", me["name"]
    assert_equal @hub.id, me.dig("current_hub", "id")
    assert_equal [], me["hubs"]
    assert_equal [], me["grants"]
    assert_equal [], me.dig("token", "effective_scopes")
    assert_equal false, me["superadmin"]
    assert_equal true, me["espace_membre"]
    assert_nil me["impersonation"]
  end

  test "sans cookie, sans jeton : 401" do
    get "/api/v1/me"
    assert_response :unauthorized
  end

  # ── L'espace membre s'ouvre ───────────────────────────────────────────────
  test "elle lit l'accueil, l'adhésion et le marché des membres, comme le portail" do
    entrer_par_le_portail
    %w[/api/v1/my/member_home /api/v1/my/membership /api/v1/my/marketplace /api/v1/my/semos/wallet].each do |chemin|
      get chemin
      assert_response :success, "#{chemin} : #{response.body}"
    end
  end

  test "elle écrit un geste de membre depuis la même origine, jamais d'une autre" do
    entrer_par_le_portail
    patch "/api/v1/my/profile", params: { bio: "Je sème." }, as: :json
    assert_response :forbidden
    assert_equal "cross_origin", code

    patch "/api/v1/my/profile", params: { bio: "Je sème." }, as: :json, headers: { "Origin" => "https://pirate.example" }
    assert_response :forbidden
    assert_equal "cross_origin", code
    assert_nil @membre.reload.bio.presence

    patch "/api/v1/my/profile", params: { bio: "Je sème." }, as: :json, headers: ORIGINE
    assert_response :success, response.body
    assert_includes @membre.reload.bio, "Je sème."
  end

  test "elle vote pour le Hero du mois comme le portail : l'espace lit la fiche de la session" do
    Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2, status: "open")
    entrer_par_le_portail
    get "/api/v1/my/missions/hero-month", params: { hub_id: @hub.id }
    assert_response :success, response.body
    assert_equal @hub.id, json.dig("hero_month", "hub", "id")
  end

  # ── Tout le reste est refusé ──────────────────────────────────────────────
  test "toute API d'équipe répond 403 member_session_only, en lecture" do
    entrer_par_le_portail
    ROUTES_D_EQUIPE.each do |chemin|
      get chemin
      assert_response :forbidden, "#{chemin} devait être refusé : #{response.status}"
      assert_equal "member_session_only", code, chemin
    end
  end

  test "toute API d'équipe répond 403 member_session_only, en écriture même origine" do
    entrer_par_le_portail
    post "/api/v1/recordings", params: { type: "Message" }, as: :json, headers: ORIGINE
    assert_response :forbidden
    assert_equal "member_session_only", code
    post "/api/v1/direct_uploads", params: { filename: "a.png", byte_size: 10, checksum: "x" }, as: :json, headers: ORIGINE
    assert_equal "member_session_only", code
  end

  test "un jeton Bearer d'équipe ou d'ailleurs n'est pas rattrapé par le cookie du portail" do
    entrer_par_le_portail
    get "/api/v1/my/member_home", headers: { "Authorization" => "Bearer faux" }
    assert_response :unauthorized
  end

  test "les scopes d'équipe ne se portent pas : aucun hub d'équipe, X-Hub-Id d'un autre hub refusé" do
    entrer_par_le_portail
    get "/api/v1/my/membership", headers: { "X-Hub-Id" => @autre_hub.id.to_s }
    assert_response :unprocessable_content
    assert_equal "hub_required", code
    get "/api/v1/my/membership", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
  end

  # ── Une fiche qui a AUSSI un User ─────────────────────────────────────────
  test "une fiche avec un User n'est jamais élevée : le cookie du portail seul reste membre seulement" do
    user = users(:two)
    membre = user.member
    MemberEnrollment.create!(member: membre, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date) unless membre.asbl_member?
    entrer_par_le_portail(membre)

    get "/api/v1/me"
    assert_equal "member_only", json.dig("me", "session_kind")
    assert_equal [], json.dig("me", "grants")

    get "/api/v1/projects"
    assert_response :forbidden
    assert_equal "member_session_only", code
  end

  test "avec une session d'équipe valide, elle gagne : le cookie du portail n'y ajoute ni n'y retire rien" do
    user = users(:two)
    membre = user.member
    MemberEnrollment.create!(member: membre, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date) unless membre.asbl_member?
    entrer_par_le_portail(membre)
    sign_in_as user

    get "/api/v1/me", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_equal "team", json.dig("me", "session_kind")
    assert_equal user.id, json.dig("me", "id")
  end

  test "le cookie du portail d'une AUTRE personne ne se mêle pas à la session d'équipe" do
    entrer_par_le_portail # Camille
    sign_in_as users(:one)
    get "/api/v1/me", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_equal "team", json.dig("me", "session_kind")
    assert_equal users(:one).id, json.dig("me", "id")
  end

  # ── Prise d'identité du portail : lecture seule ──────────────────────────
  test "une prise d'identité du portail lit, mais ne fait aucun geste au nom de la personne" do
    entrer_par_prise_d_identite
    get "/api/v1/me"
    assert_response :success
    assert_equal true, json.dig("me", "portal_impersonation")

    get "/api/v1/my/member_home"
    assert_response :success

    patch "/api/v1/my/profile", params: { bio: "Écrit à sa place" }, as: :json, headers: ORIGINE
    assert_response :forbidden
    assert_equal "impersonation_refused", code
    assert_nil @membre.reload.bio.presence

    post "/api/v1/my/member_home/directory_join", as: :json, headers: ORIGINE
    assert_equal "impersonation_refused", code
    assert_not @membre.reload.visible_in_directory
  end

  test "une prise d'identité du portail n'ouvre pas non plus l'équipe" do
    entrer_par_prise_d_identite
    get "/api/v1/projects"
    assert_equal "member_session_only", code
  end

  test "pendant une prise d'identité du portail, on peut toujours s'en aller" do
    entrer_par_prise_d_identite
    delete "/api/v1/my/session", headers: ORIGINE
    assert_response :success
    assert cookies[:my_semisto_impersonation].blank?
    get "/api/v1/me"
    assert_response :unauthorized
  end

  # ── Fermeture, expiration, retrait des droits ────────────────────────────
  test "se déconnecter par l'API ferme la session du portail" do
    entrer_par_le_portail
    delete "/api/v1/my/session", headers: ORIGINE
    assert_response :success
    assert_equal "/my/login", json["redirect"]
    get "/api/v1/me"
    assert_response :unauthorized
  end

  test "se déconnecter de l'app ferme aussi le portail, et inversement" do
    user = users(:two)
    entrer_par_le_portail(user.member)
    sign_in_as user
    delete session_path
    get "/api/v1/me"
    assert_response :unauthorized, "ni l'app ni le portail ne rouvrent la porte"
  end

  test "la déconnexion du portail ferme la session membre de l'API" do
    entrer_par_le_portail
    delete "/my/logout"
    get "/api/v1/me"
    assert_response :unauthorized
  end

  test "la déconnexion du portail ferme aussi la session d'équipe de ce navigateur, hors prise d'identité" do
    user = users(:two)
    entrer_par_le_portail(user.member)
    sign_in_as user
    delete "/my/logout"
    get "/api/v1/me"
    assert_response :unauthorized
  end

  test "la session expire avec son cookie : 30 jours et un peu plus, plus d'API" do
    entrer_par_le_portail
    get "/api/v1/me"
    assert_response :success
    travel 31.days
    get "/api/v1/me"
    assert_response :unauthorized
  end

  test "la porte est relue à chaque requête : une adhésion retirée ferme l'API" do
    entrer_par_le_portail
    get "/api/v1/my/member_home"
    assert_response :success
    @membre.member_enrollments.destroy_all
    get "/api/v1/my/member_home"
    assert_response :unauthorized
  end

  test "une fiche supprimée ne laisse pas de session" do
    entrer_par_le_portail
    @membre.member_enrollments.destroy_all
    @membre.destroy!
    get "/api/v1/me"
    assert_response :unauthorized
  end

  # ── Le HTML de l'app ──────────────────────────────────────────────────────
  test "/app sert les écrans de l'espace membre à la session du portail, et rien d'autre" do
    avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    entrer_par_le_portail
    %w[/app/member /app/member/missions/hero-month /app/semos /app/marketplace /app/news/12].each do |chemin|
      get chemin
      assert_response :success, chemin
      assert_includes response.body, %(<div id="root"></div>), chemin
      assert_includes response.body, %(<meta name="session-kind" content="member_only">), chemin
    end
    %w[/app /app/projets /app/administratif /app/academy /app/account /app/network/hubs].each do |chemin|
      get chemin
      assert_redirected_to "/app/member", chemin
    end
  ensure
    SpaController.html_path = avant
  end

  test "/app sans aucune session renvoie toujours vers la connexion" do
    get "/app/member"
    assert_redirected_to new_session_path
  end

  test "/app avec un cookie du portail de quelqu'un qui n'a plus de porte renvoie vers la connexion" do
    entrer_par_le_portail
    @membre.member_enrollments.destroy_all
    get "/app/member"
    assert_redirected_to new_session_path
  end

  test "/app avec une session d'équipe n'est pas restreint" do
    avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    sign_in_as users(:one)
    get "/app/projets"
    assert_response :success
    assert_not_includes response.body, "session-kind"
  ensure
    SpaController.html_path = avant
  end

  # ── Un nouveau contrôleur d'équipe est fermé par défaut ──────────────────
  test "tout contrôleur de l'API qui ne se déclare pas pour l'espace membre est fermé" do
    Rails.application.eager_load!
    ouverts = Api::V1::BaseController.descendants.select(&:member_session_served).map(&:name)
    assert_includes ouverts, "Api::V1::MeController"
    assert_includes ouverts, "Api::V1::MyMemberHomesController"
    refute_includes ouverts, "Api::V1::ProjectsController"
    refute_includes ouverts, "Api::V1::RecordingsController"
    refute_includes ouverts, "Api::V1::DirectUploadsController"
    assert_empty ouverts.grep(/Administratio|Financio|Academio|HubSettings|Network|Conception/),
                 "aucune lentille d'équipe n'est ouverte à la session du portail"
  end
end
