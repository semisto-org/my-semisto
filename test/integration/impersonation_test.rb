require "test_helper"

# ISC-239/240 (#131) — impersonation superadmin auditée.
# Garde-fous (2FA reportée, décision 2026-07-02 c) : journal complet + bandeau
# permanent + attribution annotée. Cycle complet + négatifs.
#
# ISC-1231→1234 (#1241) — LA CIBLE EST N'IMPORTE QUEL UTILISATEUR.
#
# Le périmètre provisoire de #130 (« jamais un simple membre ») est renversé :
# `@target` est ici un SIMPLE MEMBRE du hub (le rôle de la fixture, laissé tel
# quel), si bien que le cycle complet ci-dessous — démarrage, bandeau,
# attribution, sortie — est désormais prouvé sur le cas que Michael a demandé le
# 2026-09-15, et non plus sur un admin. Les refus qui SUBSISTENT ont chacun leur
# test, plus bas : pas soi-même, pas un compte non humain, pas de cible sans
# adhésion dans le hub choisi, pas d'empilement.
class ImpersonationTest < ActionDispatch::IntegrationTest
  setup do
    @superadmin = users(:one)
    @superadmin.update!(superadmin: true)
    @hub = hubs(:wallonie)
    @target = users(:two) # simple MEMBRE du hub (fixture `two_wallonie`, role: member)
  end

  def sign_in_superadmin
    sign_in_as @superadmin
    post switch_hub_path(@hub)
  end

  def start_impersonation
    post network_impersonations_path, params: { user_id: @target.id, hub_id: @hub.id }
    ImpersonationSession.order(:id).last
  end

  # --- Démarrage + journal (ISC-240, ISC-1231) ------------------------------

  test "un superadmin démarre l'impersonation d'un SIMPLE MEMBRE et le bandeau apparaît" do
    sign_in_superadmin
    assert_equal "member", memberships(:two_wallonie).role, "la cible du cycle complet est bien un simple membre"

    # v2 : la recherche est servie par l'API de l'app (`/app/network/impersonations`).
    get api_v1_network_impersonations_path(q: @target.email_address)
    assert_response :success
    assert_includes response.parsed_body.dig("impersonations", "results").map { |r| r["user_id"] }, @target.id

    imp = nil
    assert_difference -> { ImpersonationSession.count }, 1 do
      imp = start_impersonation
    end
    assert_equal @superadmin, imp.superadmin
    assert_equal @target, imp.target_user
    assert_equal @hub, imp.hub
    assert imp.open?, "la session d'origine reste ouverte/identifiable"
    assert_redirected_to root_path

    follow_redirect!
    assert_response :success
    assert_select "[data-testid=impersonation-banner]"
    assert_select "[data-testid=impersonation-quit]"
    assert_match @target.display_name, response.body
  end

  test "un superadmin peut toujours entrer dans la peau d'un ADMIN de hub" do
    sign_in_superadmin
    memberships(:two_wallonie).update!(role: "admin")

    assert_difference -> { ImpersonationSession.count }, 1 do
      start_impersonation
    end
    assert_redirected_to root_path
    assert_equal "admin", ImpersonationSession.order(:id).last.target_role
  end

  # --- Attribution annotée (ISC-239) ----------------------------------------

  test "les actions pendant l'impersonation portent l'acteur réel" do
    sign_in_superadmin
    project = Project.create!(hub: @hub, name: "Onboarding", kind: "circle", creator: @superadmin)
    project.project_memberships.create!(user: @target)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @superadmin).root_recording

    imp = start_impersonation

    assert_difference -> { Message.count }, 1 do
      post message_board_messages_path(board),
           params: { message: { title: "Bienvenue", category: "Annonce", body: "<div>Salut</div>" } }
    end

    message = Recording.where(recordable_type: "Message").order(:id).last
    event = Event.where(target: message, action: "created").last
    assert_not_nil event
    assert_equal @target, event.actor,             "côté hub, l'action apparaît comme celle de l'impersoné"
    assert_equal imp, event.impersonation_session, "l'Event est rattaché à la session d'impersonation"
    assert_equal @superadmin, event.real_actor,    "l'acteur réel annoté est le superadmin"
    assert event.impersonated?
  end

  test "hors impersonation, un Event n'est pas annoté" do
    sign_in_superadmin
    project = Project.create!(hub: @hub, name: "Direct", kind: "circle", creator: @superadmin)
    project.project_memberships.create!(user: @superadmin)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @superadmin).root_recording

    post message_board_messages_path(board),
         params: { message: { title: "Note", category: "Annonce", body: "<div>x</div>" } }

    message = Recording.where(recordable_type: "Message").order(:id).last
    event = Event.where(target: message, action: "created").last
    assert_nil event.impersonation_session_id
    assert_equal @superadmin, event.real_actor
    assert_not event.impersonated?
  end

  # --- ISC-1233 : l'expérience EST celle de la cible, sans pouvoir caché -----

  test "un impersoné ne peut pas atteindre /network" do
    sign_in_superadmin
    start_impersonation
    get network_root_path
    assert_redirected_to root_path
    get network_impersonations_path
    assert_redirected_to root_path
  end

  test "en peau de simple membre, le superadmin perd AUSSI les écrans réservés aux admins du hub" do
    sign_in_superadmin
    # Avant : le superadmin est admin de Wallonie, Adminland lui est ouverte.
    get adminland_root_path
    assert_response :success

    start_impersonation

    # Après : la garde d'Adminland (`require_admin`) s'applique à la CIBLE, qui
    # n'est qu'un simple membre. Aucun pouvoir ne transite par l'impersonation.
    get adminland_root_path
    assert_redirected_to root_path
    assert_equal I18n.t("flash.tenancy.admins_only"), flash[:alert]
  end

  test "le bandeau d'un simple membre impersoné est joignable depuis TOUTE page" do
    sign_in_superadmin
    project = Project.create!(hub: @hub, name: "Bandeau", kind: "circle", creator: @superadmin)
    project.project_memberships.create!(user: @target)
    start_impersonation

    [ root_path, project_path(project), account_path ].each do |chemin|
      get chemin
      assert_response :success, "#{chemin} doit rester joignable par l'impersoné"
      assert_select "[data-testid=impersonation-banner]", { count: 1 }, "pas de bandeau sur #{chemin}"
      assert_select "[data-testid=impersonation-quit]", { count: 1 }, "pas de sortie sur #{chemin}"
    end
  end

  # --- Sortie explicite (ended_at posé, retour superadmin) -------------------

  test "quitter l'impersonation la clôt et restaure le superadmin" do
    sign_in_superadmin
    imp = start_impersonation

    delete impersonation_path
    assert_redirected_to network_impersonations_path
    assert_not_nil imp.reload.ended_at
    assert_not imp.open?

    # De retour en superadmin : /network est de nouveau accessible (redirige vers les hubs).
    get network_root_path
    assert_redirected_to "/app/network/hubs"
    # Et plus de bandeau.
    get root_path
    assert_select "[data-testid=impersonation-banner]", false
  end

  test "la sortie est joignable et ne laisse jamais coincé même appelée à vide" do
    sign_in_superadmin # pas d'impersonation active
    delete impersonation_path
    assert_redirected_to root_path
  end

  # --- Négatifs (ISC-240 / ISC-1231 anti) -----------------------------------

  test "un non-superadmin ne peut JAMAIS démarrer d'impersonation" do
    sign_in_as @target
    post switch_hub_path(@hub)

    assert_no_difference -> { ImpersonationSession.count } do
      post network_impersonations_path, params: { user_id: @superadmin.id, hub_id: @hub.id }
    end
    assert_redirected_to root_path

    get network_impersonations_path
    assert_redirected_to root_path
  end

  test "refus : s'impersonner soi-même" do
    sign_in_superadmin

    assert_no_difference -> { ImpersonationSession.count } do
      post network_impersonations_path, params: { user_id: @superadmin.id, hub_id: @hub.id }
    end
    assert_redirected_to network_impersonations_path
    assert_equal I18n.t("network.impersonation.not_self"), flash[:alert]
  end

  test "refus : une cible sans adhésion dans le hub choisi" do
    sign_in_superadmin
    autre_hub = hubs(:catalunya)
    assert_not autre_hub.memberships.exists?(user_id: @target.id), "prérequis : la cible n'est pas de ce hub"

    assert_no_difference -> { ImpersonationSession.count } do
      post network_impersonations_path, params: { user_id: @target.id, hub_id: autre_hub.id }
    end
    assert_redirected_to network_impersonations_path
    assert_equal I18n.t("network.impersonation.not_member"), flash[:alert]
  end

  test "refus : Nova, même membre du hub" do
    sign_in_superadmin
    nova = User.nova
    Membership.find_or_create_by!(user: nova, hub: @hub) { |m| m.role = "member" }

    assert_no_difference -> { ImpersonationSession.count } do
      post network_impersonations_path, params: { user_id: nova.id, hub_id: @hub.id }
    end
    assert_redirected_to network_impersonations_path
    assert_equal I18n.t("network.impersonation.not_human"), flash[:alert]
  end

  test "refus : on n'empile pas une impersonation dans une impersonation" do
    sign_in_superadmin
    # La cible est elle-même superadmin : sans le garde-fou #892, elle pourrait
    # repartir de /network et empiler une seconde prise d'identité.
    @target.update!(superadmin: true)
    start_impersonation

    tiers = User.create!(email_address: "tiers@example.com", first_name: "Tiers", password: "password")
    Membership.create!(user: tiers, hub: @hub, role: "member")

    assert_no_difference -> { ImpersonationSession.count } do
      post network_impersonations_path, params: { user_id: tiers.id, hub_id: @hub.id }
    end
    assert_redirected_to root_path
    assert_equal I18n.t("network.impersonation.already_impersonating"), flash[:alert]
  end

  # --- ISC-1232 : la recherche remplace la liste plate ----------------------

  class Recherche < ActionDispatch::IntegrationTest
    setup do
      @superadmin = users(:one)
      @superadmin.update!(superadmin: true)
      @hub = hubs(:wallonie)
      @autre_hub = hubs(:catalunya)

      @camille = User.create!(email_address: "camille@example.com", first_name: "Camille",
                              last_name: "Delvaux", password: "password")
      Membership.create!(user: @camille, hub: @hub, role: "member")

      sign_in_as @superadmin
      post switch_hub_path(@hub)
    end

    def resultats(q = nil)
      get api_v1_network_impersonations_path(q: q)
      assert_response :success
      response.parsed_body["impersonations"]
    end

    test "/network/impersonations mène à l'écran de l'app, la recherche gardée" do
      get network_impersonations_path(q: "delv")
      assert_redirected_to "/app/network/impersonations?q=delv"
      get network_impersonations_path
      assert_redirected_to "/app/network/impersonations"
    end

    test "sans recherche, aucune ligne de candidat n'est rendue" do
      assert_equal [], resultats["results"]
    end

    test "la recherche « delv » retourne Camille Delvaux, avec son hub, son rôle et « Entrer »" do
      lignes = resultats("delv")["results"]
      assert_equal 1, lignes.size
      assert_equal({ "user_id" => @camille.id, "name" => "Camille Delvaux", "display_name" => @camille.display_name,
                     "email" => "camille@example.com", "hub" => { "id" => @hub.id, "name" => @hub.name },
                     "role" => "member", "role_label" => I18n.t("network.impersonation.role_member") }, lignes.first)
    end

    test "la recherche trouve aussi par e-mail" do
      assert_equal 1, resultats("camille@example")["results"].size
    end

    test "une ligne PAR HUB : la même personne membre de deux hubs donne deux lignes" do
      Membership.create!(user: @camille, hub: @autre_hub, role: "admin")

      lignes = resultats("delv")["results"]
      assert_equal 2, lignes.size
      assert_equal %w[admin member], lignes.map { |l| l["role"] }.sort
      assert_equal [ @autre_hub.id, @hub.id ].sort, lignes.map { |l| l.dig("hub", "id") }.sort
    end

    test "la recherche ne se propose jamais soi-même, ni un compte non humain" do
      @superadmin.update!(first_name: "Camille", last_name: "Delaunay")
      nova = User.nova
      nova.update!(first_name: "Camille") # même motif, mais kind: "ai"
      Membership.find_or_create_by!(user: nova, hub: @hub) { |m| m.role = "member" }

      lignes = resultats("camille")["results"]
      assert_equal [ @camille.id ], lignes.map { |l| l["user_id"] }, "seule Camille Delvaux est proposable"
    end

    test "une recherche sans résultat le dit, et ne rend aucun bouton d'entrée" do
      r = resultats("zzzzzz")
      assert_equal [], r["results"]
      assert_equal false, r["truncated"]
    end

    test "la recherche est bornée, et le dit quand elle déborde" do
      plafond = Api::V1::Network::ImpersonationsController::RESULTS_MAX
      (plafond + 1).times do |i|
        u = User.create!(email_address: "delvaux#{i}@example.com", first_name: "Personne#{i}",
                         last_name: "Delvaux", password: "password")
        Membership.create!(user: u, hub: @hub, role: "member")
      end

      r = resultats("delvaux")
      assert_equal plafond, r["results"].size
      assert_equal true, r["truncated"]
      assert_equal plafond, r["results_max"]
    end

    test "un non-superadmin n'atteint jamais la recherche" do
      sign_out
      sign_in_as @camille
      post switch_hub_path(@hub)

      get network_impersonations_path(q: "delv")
      assert_redirected_to root_path
      get api_v1_network_impersonations_path(q: "delv")
      assert_response :forbidden
    end
  end

  # --- ISC-1363/1364 (#1321) : le bandeau se replie, l'éditeur garde son bas ---
  #
  # Michael, en visio le 2026-09-19, sous prise d'identité : « les outils du bas
  # de l'éditeur n'apparaissent pas ». Deux défauts qui se cumulaient — un
  # bandeau de 40 px DANS LE FLUX d'un `body` en `h-dvh overflow-hidden`, et un
  # bandeau qui ne se repliait pas. Les deux sont couverts ici ; la preuve
  # VISUELLE (le dernier pixel réellement cliquable) est au banc système.
  class Bandeau < ActionDispatch::IntegrationTest
    setup do
      @superadmin = users(:one)
      @superadmin.update!(superadmin: true)
      @hub = hubs(:wallonie)
      @target = users(:two)

      sign_in_as @superadmin
      post switch_hub_path(@hub)
      post network_impersonations_path, params: { user_id: @target.id, hub_id: @hub.id }
    end

    # La bascule telle que Turbo la poste depuis le `button_to` du bandeau.
    def replier!
      patch impersonation_banner_path, headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    def poser_un_design(nom)
      design = Project.create!(hub: @hub, name: nom, kind: "design",
                               creator: @superadmin, access: "all_access")
      scene = Recording.compose!(bucket: design, creator: @superadmin,
                                 recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
      Tool.create!(project: design, kind: "plan", root_recording: scene, position: 99)
      design
    end

    test "le bandeau arrive DÉPLIÉ, avec sa réduction et sa sortie" do
      get root_path
      assert_select "[data-testid=impersonation-banner]", 1
      assert_select "[data-testid=impersonation-collapse]", 1
      assert_select "[data-testid=impersonation-quit]", 1
      assert_select "[data-testid=impersonation-tab]", false
    end

    test "PATCH /impersonation/banner en turbo_stream remplace le bandeau par la languette" do
      replier!
      assert_response :success
      assert_equal "text/vnd.turbo-stream.html", response.media_type
      assert_match 'target="impersonation-banner"', response.body
      assert_match "impersonation-tab", response.body
      assert_no_match(/impersonation-quit/, response.body, "la sortie n'est PAS sur la languette")
    end

    test "la page SUIVANTE arrive déjà repliée — aucun flash du bandeau complet" do
      replier!
      get root_path
      assert_select "[data-testid=impersonation-banner]", false
      assert_select "[data-testid=impersonation-tab]", 1
      # La languette dit toujours POUR QUI l'on agit (ISC-239 reste vrai).
      assert_match @target.display_name, response.body
      # Elle est hors du flux : aucune hauteur volée à l'écran qui la porte.
      assert_select "#impersonation-banner[class*=fixed]", 1
    end

    test "un second PATCH redéploie le bandeau complet" do
      replier!
      replier!
      assert_match "impersonation-quit", response.body

      get root_path
      assert_select "[data-testid=impersonation-banner]", 1
      assert_select "[data-testid=impersonation-tab]", false
    end

    test "sans Turbo, la bascule renvoie d'où l'on vient" do
      get account_path
      patch impersonation_banner_path, headers: { "Referer" => account_url }
      assert_redirected_to account_url

      follow_redirect!
      assert_select "[data-testid=impersonation-tab]", 1
    end

    test "la prise d'identité SUIVANTE repart dépliée — la sécurité recommence au maximum" do
      replier!
      delete impersonation_path
      assert_response :redirect

      post network_impersonations_path, params: { user_id: @target.id, hub_id: @hub.id }
      get root_path
      assert_select "[data-testid=impersonation-banner]", 1, "le bandeau doit repartir DÉPLIÉ"
      assert_select "[data-testid=impersonation-tab]", false
    end

    test "la bascule est joignable par l'impersoné, qui n'est pas superadmin" do
      assert_not @target.superadmin?, "prérequis : la cible n'est pas superadmin"
      replier!
      assert_response :success
    end

    test "hors prise d'identité, la bascule ne pose rien et ne coince jamais" do
      delete impersonation_path
      patch impersonation_banner_path
      assert_response :redirect
      get root_path
      assert_select "[data-testid=impersonation-banner]", false
      assert_select "[data-testid=impersonation-tab]", false
    end

    # --- ISC-1363 : le layout de l'éditeur laisse sa place au bandeau ---------

    test "l'éditeur Conception compose une COLONNE : bandeau flex-none, éditeur min-h-0 flex-1" do
      design = poser_un_design("Jardin-forêt Gaëtan")

      get project_conception_editor_path(design)
      assert_response :success

      # Le body EST la colonne (et non plus `h-dvh` + 40 px de bandeau en trop).
      assert_select "body[class*='flex h-dvh flex-col']", 1
      # Le bandeau y garde sa hauteur naturelle sans manger celle du contenu…
      assert_select "#impersonation-banner[class*=flex-none]", 1
      # …et la racine de l'éditeur prend TOUT le reste, sans réclamer 100dvh à
      # elle seule par-dessus la hauteur du bandeau.
      assert_select "div[class*='min-h-0 flex-1'] > div[class*='h-full'][data-controller*=concept-canvas]", 1
      assert_select "[data-controller*=concept-canvas][class*=h-dvh]", false
    end

    # ISC-1363, le relevé : l'AUTRE montage plein-hauteur du dépôt, `application`
    # en `fill_height` (le chat, le ping, les notes). Lui ne coupait pas — sa
    # chaîne `body → main` était déjà une colonne flex — mais il ne le disait
    # nulle part : le bandeau n'y était `flex-none` par aucune règle, seulement
    # par chance. Il l'est maintenant, et ce test le tient.
    test "l'autre montage plein-hauteur (chat, `fill_height`) ne coupe pas non plus" do
      projet = Project.create!(hub: @hub, name: "Cercle du soir", kind: "circle", creator: @superadmin)
      [ @superadmin, @target ].each { |u| projet.project_memberships.create!(user: u) }
      salon = projet.install_tool!(kind: "campfire", name: "Chat", creator: @superadmin).root_recording

      get messagerie_salon_path(salon)
      assert_response :success
      assert_select "body[class*='flex h-dvh flex-col']", 1
      assert_select "#impersonation-banner[class*=flex-none]", 1
      assert_select "main[class*='min-h-0 flex-1']", 1
    end

    test "sous l'éditeur aussi, la languette remplace le bandeau" do
      design = poser_un_design("Jardin-forêt replié")

      replier!
      get project_conception_editor_path(design)
      assert_response :success
      assert_select "[data-testid=impersonation-banner]", false
      assert_select "[data-testid=impersonation-tab]", 1
    end
  end

  # --- ISC-1234 : l'audit sait si c'était un membre ou un admin -------------

  test "le journal enregistre le rôle de la cible à l'entrée" do
    sign_in_superadmin
    imp = start_impersonation
    assert_equal "member", imp.target_role

    # Le rôle est FIGÉ : la promotion ultérieure de la cible ne réécrit pas le journal.
    memberships(:two_wallonie).update!(role: "admin")
    assert_equal "member", imp.reload.target_role
  end

  test "le journal affiche le rôle de la cible" do
    sign_in_superadmin
    ImpersonationSession.create!(superadmin: @superadmin, target_user: @target, hub: @hub,
                                 started_at: 2.hours.ago, ended_at: 1.hour.ago)

    get api_v1_network_impersonations_path
    assert_response :success
    ligne = response.parsed_body.dig("impersonations", "journal").first
    assert_equal "member", ligne["target_role"]
    assert_equal I18n.t("network.impersonation.role_member"), ligne["target_role_label"]
  end

  # v2 : l'app React prend et rend l'identité par /api/v1, mais l'invariant
  # tient : AUCUN jeton d'API ne déclenche une prise d'identité. Les seules
  # routes sont celles-ci (liste close), et chaque geste refuse un jeton Bearer
  # (403 screen_only, prouvé dans `ApiImpersonationsTest`) : il ne bascule que
  # les cookies du navigateur de l'écran.
  test "l'API /api/v1 n'expose que les routes d'impersonation de l'écran, liste close" do
    api = Rails.application.routes.routes.map { |r| [ r.verb, r.path.spec.to_s ] }.select { |_, p| p.start_with?("/api/") }
    assert api.any?, "prérequis : l'API expose bien des routes"
    routes = api.select { |_, p| p.include?("impersonation") }.map { |v, p| "#{v} #{p.delete_suffix("(.:format)")}" }.sort
    assert_equal [
      "DELETE /api/v1/impersonation",
      "GET /api/v1/network/impersonations",
      "PATCH /api/v1/impersonation/banner",
      "POST /api/v1/network/impersonations"
    ], routes
  end

  # --- Sessions « oubliées » > 24 h signalées dans le journal ----------------

  test "une session ouverte depuis plus de 24 h est signalée dans le journal" do
    sign_in_superadmin
    ImpersonationSession.create!(superadmin: @superadmin, target_user: @target, hub: @hub, started_at: 25.hours.ago)

    get api_v1_network_impersonations_path
    assert_response :success
    assert_equal [ true ], response.parsed_body.dig("impersonations", "open").map { |l| l["stale"] }
  end

  test "le journal liste les impersonations passées" do
    sign_in_superadmin
    ImpersonationSession.create!(superadmin: @superadmin, target_user: @target, hub: @hub,
                                 started_at: 2.hours.ago, ended_at: 1.hour.ago)

    get api_v1_network_impersonations_path
    assert_response :success
    journal = response.parsed_body.dig("impersonations", "journal")
    assert_equal 1, journal.size
    assert_equal({ "id" => @superadmin.id, "name" => @superadmin.display_name }, journal.first["superadmin"])
    assert_equal({ "id" => @target.id, "name" => @target.display_name }, journal.first["target"])
  end
end
