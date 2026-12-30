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
    /api/v1/recordings /api/v1/my/projects /api/v1/hubs /api/v1/my/administration/journal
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
  test "elle lit l'accueil unique, l'adhésion et le marché des membres, comme le portail" do
    entrer_par_le_portail
    get "/api/v1/home"
    assert_response :success, response.body
    home = json["home"]
    assert_nil home["agir"], "le portail n'a pas les blocs d'équipe"
    assert_nil home["semaine"]
    assert_nil home["projets"]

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

  # Interface unique (2026-12-16) : l'admin connecté à l'équipe qui prend l'identité
  # d'un membre voit l'espace du MEMBRE dans l'app, pas le sien, et en sort intact.
  test "une prise d'identité du portail passe avant la session d'équipe de l'admin, en lecture seule" do
    sign_in_as users(:one)
    entrer_par_prise_d_identite
    get "/api/v1/me"
    assert_response :success
    assert_equal "member_only", json.dig("me", "session_kind")
    assert_equal true, json.dig("me", "portal_impersonation")
    assert_equal "Camille Portail", json.dig("me", "name")

    get "/api/v1/projects"
    assert_equal "member_session_only", code

    patch "/api/v1/my/profile", params: { bio: "Écrit à sa place" }, as: :json, headers: ORIGINE
    assert_equal "impersonation_refused", code
  end

  test "quitter une prise d'identité du portail rend l'admin à sa session d'équipe, intacte" do
    sign_in_as users(:one)
    entrer_par_prise_d_identite
    delete "/api/v1/my/session", headers: ORIGINE
    assert_response :success
    assert_equal "/app/network/impersonations", json["redirect"]
    assert cookies[:my_semisto_impersonation].blank?

    get "/api/v1/me", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_equal "team", json.dig("me", "session_kind")
    assert_equal users(:one).id, json.dig("me", "id")
  end

  test "/app s'ouvre sur l'espace du membre pendant la prise d'identité du portail d'un admin" do
    avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    sign_in_as users(:one)
    entrer_par_prise_d_identite
    get "/app"
    assert_response :success
    assert_includes response.body, %(<meta name="session-kind" content="member_only">)
    get "/app/projects"
    assert_redirected_to "/app"
  ensure
    SpaController.html_path = avant
  end

  # ── Fermeture, expiration, retrait des droits ────────────────────────────
  test "se déconnecter par l'API ferme la session du portail" do
    entrer_par_le_portail
    delete "/api/v1/my/session", headers: ORIGINE
    assert_response :success
    assert_equal "/session/new", json["redirect"]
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

  test "la valeur brute du cookie, rejouée après 30 jours, ne rouvre rien : l'expiration est dans le cookie signé" do
    entrer_par_le_portail
    brut = cookies[:my_semisto_session]
    assert brut.present?
    travel 31.days
    # Le jar de rack-test jette lui-même un cookie expiré : on rejoue la valeur à la main.
    reset!
    get "/api/v1/me", headers: { "Cookie" => "my_semisto_session=#{brut}" }
    assert_response :unauthorized
  end

  test "une session d'équipe, le cookie du portail et une écriture d'une autre origine : 403 cross_origin, jamais un double rendu" do
    entrer_par_le_portail
    sign_in_as users(:one)
    patch "/api/v1/my/profile", params: { bio: "Je sème." }, as: :json, headers: { "Origin" => "https://pirate.example" }
    assert_response :forbidden
    assert_equal "cross_origin", code
    assert_nil @membre.reload.bio.presence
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
    %w[/app /app/member /app/member/missions/hero-month /app/semos /app/marketplace /app/news/12].each do |chemin|
      get chemin
      assert_response :success, chemin
      assert_includes response.body, %(<div id="root"></div>), chemin
      assert_includes response.body, %(<meta name="session-kind" content="member_only">), chemin
    end
    %w[/app/projects /app/administration /app/academy /app/account /app/network/hubs].each do |chemin|
      get chemin
      assert_redirected_to "/app", chemin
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
    get "/app/projects"
    assert_response :success
    assert_not_includes response.body, "session-kind"
  ensure
    SpaController.html_path = avant
  end

  # ── Un nouveau contrôleur d'équipe est fermé par défaut ──────────────────
  # La liste CLOSE de ce que la session du portail ouvre. Toute ouverture (un
  # contrôleur de plus, une route de plus sur l'un d'eux) fait échouer ce banc
  # et se relit en sécurité. Une regex de « lentilles d'équipe » ne reconnaissait
  # pas tous les noms (MyAcademy*, MyAdministratif*, MyFinances, MyHubReglages) :
  # on gèle donc les noms eux-mêmes.
  OUVERTS = %w[
    Api::V1::DirectUploadsController
    Api::V1::HomeController
    Api::V1::MeController
    Api::V1::MyActivitiesController
    Api::V1::MyAssembliesController
    Api::V1::MyDirectoryController
    Api::V1::MyExperienceController
    Api::V1::MyHerbariaController
    Api::V1::MyHeroMonthController
    Api::V1::MyMarketplaceController
    Api::V1::MyMarketplaceListingsController
    Api::V1::MyMarketplaceOrdersController
    Api::V1::MyMarketplaceReviewController
    Api::V1::MyMemberCardController
    Api::V1::MyMemberHomesController
    Api::V1::MyMembershipController
    Api::V1::MyMissionAdminController
    Api::V1::MyMissionLifeController
    Api::V1::MyMissionTeamController
    Api::V1::MyMissionsController
    Api::V1::MyNewsController
    Api::V1::MyNotebookProposalsController
    Api::V1::MyNotebookRequestsController
    Api::V1::MyNotebookWorkshopController
    Api::V1::MyNotebooksController
    Api::V1::MyNurseryController
    Api::V1::MyProfileController
    Api::V1::MySemosCharterController
    Api::V1::MySemosController
    Api::V1::MySemosGuideController
    Api::V1::MySemosOutletsController
    Api::V1::MySemosTransfersController
    Api::V1::MySessionController
    Api::V1::MyTrainerController
    Api::V1::MyWelcomeDayController
  ].freeze

  ROUTES_OUVERTES = %w[
    api/v1/direct_uploads#create
    api/v1/home#show
    api/v1/me#show
    api/v1/my_activities#album
    api/v1/my_activities#carpooling
    api/v1/my_activities#carpooling_contact
    api/v1/my_activities#create_documents
    api/v1/my_activities#destroy_document
    api/v1/my_activities#feedback
    api/v1/my_activities#index
    api/v1/my_activities#show
    api/v1/my_assemblies#show
    api/v1/my_directory#index
    api/v1/my_directory#show
    api/v1/my_experience#attendance
    api/v1/my_experience#conversation
    api/v1/my_experience#create_expense
    api/v1/my_experience#destroy_expense
    api/v1/my_experience#email
    api/v1/my_experience#expenses
    api/v1/my_experience#index
    api/v1/my_experience#save_attendance
    api/v1/my_experience#show
    api/v1/my_experience#write
    api/v1/my_herbaria#show
    api/v1/my_hero_month#show
    api/v1/my_hero_month#vote
    api/v1/my_marketplace#index
    api/v1/my_marketplace_listings#archive
    api/v1/my_marketplace_listings#create
    api/v1/my_marketplace_listings#edit
    api/v1/my_marketplace_listings#new
    api/v1/my_marketplace_listings#republish
    api/v1/my_marketplace_listings#show
    api/v1/my_marketplace_listings#update
    api/v1/my_marketplace_orders#accept
    api/v1/my_marketplace_orders#cancel
    api/v1/my_marketplace_orders#create
    api/v1/my_marketplace_orders#index
    api/v1/my_marketplace_orders#pay
    api/v1/my_marketplace_orders#receive
    api/v1/my_marketplace_orders#refuse
    api/v1/my_marketplace_orders#show
    api/v1/my_marketplace_review#approve
    api/v1/my_marketplace_review#index
    api/v1/my_marketplace_review#withdraw
    api/v1/my_member_card#show
    api/v1/my_member_card#update
    api/v1/my_member_homes#join_directory
    api/v1/my_member_homes#show
    api/v1/my_member_homes#snooze_directory_invite
    api/v1/my_membership#full_member_request
    api/v1/my_membership#show
    api/v1/my_mission_admin#accept
    api/v1/my_mission_admin#create
    api/v1/my_mission_admin#decline
    api/v1/my_mission_admin#edit_form
    api/v1/my_mission_admin#new_form
    api/v1/my_mission_admin#update
    api/v1/my_mission_life#complete
    api/v1/my_mission_life#create_update
    api/v1/my_mission_life#crest
    api/v1/my_mission_life#destroy_update
    api/v1/my_mission_life#handover
    api/v1/my_mission_life#pause
    api/v1/my_mission_life#remove
    api/v1/my_mission_life#renew
    api/v1/my_mission_life#resume
    api/v1/my_mission_life#thank
    api/v1/my_mission_team#accept_engagement
    api/v1/my_mission_team#assign
    api/v1/my_mission_team#clear_flag
    api/v1/my_mission_team#engagement
    api/v1/my_mission_team#envelope
    api/v1/my_mission_team#link_project
    api/v1/my_mission_team#show
    api/v1/my_mission_team#unassign
    api/v1/my_missions#index
    api/v1/my_missions#interest
    api/v1/my_missions#journey
    api/v1/my_missions#positioning
    api/v1/my_missions#proposal_form
    api/v1/my_missions#propose
    api/v1/my_missions#show
    api/v1/my_missions#unvote
    api/v1/my_missions#update_positioning
    api/v1/my_missions#vote
    api/v1/my_missions#week
    api/v1/my_missions#withdraw_interest
    api/v1/my_news#show
    api/v1/my_notebook_proposals#create
    api/v1/my_notebook_proposals#destroy
    api/v1/my_notebook_proposals#manuscript
    api/v1/my_notebook_requests#create
    api/v1/my_notebook_requests#destroy
    api/v1/my_notebook_requests#index
    api/v1/my_notebook_requests#unvote
    api/v1/my_notebook_requests#vote
    api/v1/my_notebook_workshop#index
    api/v1/my_notebook_workshop#step
    api/v1/my_notebooks#index
    api/v1/my_notebooks#show
    api/v1/my_notebooks#thank
    api/v1/my_nursery#create_request
    api/v1/my_nursery#show
    api/v1/my_profile#heroes
    api/v1/my_profile#internship
    api/v1/my_profile#remove_avatar
    api/v1/my_profile#show
    api/v1/my_profile#update
    api/v1/my_profile#visibility
    api/v1/my_semos#entries
    api/v1/my_semos#show
    api/v1/my_semos_charter#accept
    api/v1/my_semos_charter#activate
    api/v1/my_semos_charter#show
    api/v1/my_semos_guide#index
    api/v1/my_semos_guide#show
    api/v1/my_semos_outlets#buy
    api/v1/my_semos_outlets#show
    api/v1/my_semos_transfers#create
    api/v1/my_semos_transfers#show
    api/v1/my_session#destroy
    api/v1/my_trainer#index
    api/v1/my_trainer#show
    api/v1/my_welcome_day#met
    api/v1/my_welcome_day#show
  ].freeze

  test "la liste des contrôleurs ouverts à la session du portail est close" do
    Rails.application.eager_load!
    ouverts = Api::V1::BaseController.descendants.select(&:member_session_served).map(&:name)
    assert_equal OUVERTS.sort, ouverts.sort,
                 "toute ouverture se relit en sécurité : un contrôleur qui appelle serves_member_session! doit être ajouté ici après relecture"
    refute_includes ouverts, "Api::V1::ProjectsController"
    refute_includes ouverts, "Api::V1::RecordingsController"
  end

  test "la liste des routes que la session du portail ouvre est close" do
    chemins = OUVERTS.map { _1.underscore.delete_suffix("_controller") }
    routes = Rails.application.routes.routes.filter_map do |route|
      controleur = route.defaults[:controller]
      "#{controleur}##{route.defaults[:action]}" if chemins.include?(controleur)
    end
    assert_equal ROUTES_OUVERTES.sort, routes.uniq.sort,
                 "toute ouverture se relit en sécurité : une route de plus sur un contrôleur ouvert au portail est un geste de plus pour la session membre"
  end
end
