require "test_helper"

# v2 : « Prendre l'identité d'un utilisateur » dans l'app React
# (`/app/network/impersonations`) et son bandeau.
#
# Ce que ce banc gèle :
# - le journal et la recherche sont réservés aux superadmins, à l'écran seulement
#   (ils listent les membres de tous les hubs : aucun jeton Bearer) ;
# - démarrer, quitter et replier le bandeau sont des gestes de l'ÉCRAN : un jeton
#   Bearer reçoit 403 `screen_only` et rien ne bouge (l'invariant « jamais une
#   prise d'identité par jeton d'API » tient) ;
# - le démarrage passe par le même code serveur que la v1 et garde ses refus
#   (soi-même, compte non humain, sans adhésion, empilement) ;
# - la sortie reste HORS garde superadmin : la personne impersonée sort elle-même.
class ApiImpersonationsTest < ActionDispatch::IntegrationTest
  setup do
    @superadmin = users(:one)
    @superadmin.update!(superadmin: true)
    @hub = hubs(:wallonie)
    @cible = users(:two) # simple membre de Wallonie
  end

  def corps = response.parsed_body
  def ecran = { "Origin" => "http://www.example.com" }

  def demarrer(user: @cible, hub: @hub)
    post "/api/v1/network/impersonations", params: { user_id: user.id, hub_id: hub.id }, as: :json, headers: ecran
  end

  def jeton(user = @superadmin)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "test", scopes: %w[network projecto]).raw_token}" }
  end

  test "démarrer depuis l'écran bascule la session : /me devient la cible, avec le bandeau" do
    sign_in_as @superadmin
    get "/api/v1/me"
    assert_equal true, corps.dig("me", "superadmin")
    assert_nil corps.dig("me", "impersonation")

    assert_difference -> { ImpersonationSession.count }, 1 do
      demarrer
    end
    assert_response :created
    assert_equal "/app", corps["redirect"]
    assert_equal I18n.t("network.impersonation.started", name: @cible.display_name), corps["message"]
    assert_equal corps["message"], flash[:notice]
    imp = ImpersonationSession.order(:id).last
    assert_equal [ @superadmin, @cible, @hub ], [ imp.superadmin, imp.target_user, imp.hub ]

    get "/api/v1/me"
    assert_equal @cible.id, corps.dig("me", "id")
    assert_equal false, corps.dig("me", "superadmin")
    assert_equal({ "target_name" => @cible.display_name, "hub_name" => @hub.name, "collapsed" => false }, corps.dig("me", "impersonation"))
  end

  test "un jeton Bearer ne démarre jamais une prise d'identité" do
    assert_no_difference -> { ImpersonationSession.count } do
      post "/api/v1/network/impersonations", params: { user_id: @cible.id, hub_id: @hub.id }, as: :json, headers: jeton
    end
    assert_response :forbidden
    assert_equal "screen_only", corps.dig("error", "code")
  end

  test "les refus de la v1 : soi-même, compte non humain, sans adhésion dans ce hub" do
    sign_in_as @superadmin
    nova = User.nova
    Membership.find_or_create_by!(user: nova, hub: @hub) { |m| m.role = "member" }
    without_link = User.create!(email_address: "sans.lien@exemple.org", first_name: "Sans", password: "password")
    Membership.create!(user: without_link, hub: hubs(:catalunya), role: "member")

    { @superadmin => "not_self", nova => "not_human", without_link => "not_member" }.each do |user, code|
      assert_no_difference -> { ImpersonationSession.count } do
        demarrer(user: user)
      end
      assert_response :unprocessable_content
      assert_equal code, corps.dig("error", "code")
      assert_equal I18n.t("network.impersonation.#{code}"), corps.dig("error", "message")
    end
  end

  test "on n'empile pas : une cible superadmin ne repart pas d'une prise d'identité (409)" do
    @cible.update!(superadmin: true)
    sign_in_as @superadmin
    demarrer
    assert_response :created
    third_party = User.create!(email_address: "tiers@exemple.org", first_name: "Tiers", password: "password")
    Membership.create!(user: third_party, hub: @hub, role: "member")

    assert_no_difference -> { ImpersonationSession.count } do
      demarrer(user: third_party)
    end
    assert_response :conflict
    assert_equal "already_impersonating", corps.dig("error", "code")
  end

  test "un non-superadmin n'atteint ni le journal ni le démarrage" do
    sign_in_as @cible
    get "/api/v1/network/impersonations", params: { q: "a" }
    assert_response :forbidden
    assert_no_difference -> { ImpersonationSession.count } do
      demarrer(user: @superadmin)
    end
    assert_response :forbidden
  end

  test "un démarrage depuis une autre origine est refusé" do
    sign_in_as @superadmin
    assert_no_difference -> { ImpersonationSession.count } do
      post "/api/v1/network/impersonations", params: { user_id: @cible.id, hub_id: @hub.id }, as: :json,
           headers: { "Origin" => "https://pirate.example" }
    end
    assert_response :forbidden
    assert_equal "cross_origin", corps.dig("error", "code")
  end

  test "la personne impersonée quitte elle-même, et le superadmin revient" do
    sign_in_as @superadmin
    demarrer
    imp = ImpersonationSession.order(:id).last

    delete "/api/v1/impersonation", as: :json, headers: ecran
    assert_response :success
    assert_equal "/app/network/impersonations", corps["redirect"]
    assert_equal I18n.t("network.impersonation.ended", name: @cible.display_name), corps["message"]
    assert_not imp.reload.open?
    assert_equal corps["message"], flash[:notice]

    get "/api/v1/me"
    assert_equal @superadmin.id, corps.dig("me", "id")
    assert_nil corps.dig("me", "impersonation")
  end

  test "quitter purge aussi la session du portail posée par le pont de la prise d'identité" do
    sign_in_as @superadmin
    demarrer
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@cible.member) }
    assert cookies[:my_semisto_session].present?
    assert cookies[:my_semisto_impersonation].present?

    delete "/api/v1/impersonation", as: :json, headers: ecran
    assert_response :success
    assert cookies[:my_semisto_session].blank?, "my_semisto_session est purgé"
    assert cookies[:my_semisto_impersonation].blank?, "my_semisto_impersonation est purgé"
  end

  test "quitter sans prise d'identité en cours est un 409 ; un jeton Bearer reçoit 403" do
    sign_in_as @superadmin
    delete "/api/v1/impersonation", as: :json, headers: ecran
    assert_response :conflict
    assert_equal "not_impersonating", corps.dig("error", "code")

    delete "/api/v1/impersonation", as: :json, headers: jeton(@cible)
    assert_response :forbidden
    assert_equal "screen_only", corps.dig("error", "code")
  end

  test "replier puis déplier le bandeau : le même état de session que la v1" do
    sign_in_as @superadmin
    demarrer

    patch "/api/v1/impersonation/banner", as: :json, headers: ecran
    assert_response :success
    assert_equal true, corps["collapsed"]
    get "/api/v1/me"
    assert_equal true, corps.dig("me", "impersonation", "collapsed")
    # La v1 lit le même état : la languette, pas le bandeau complet.
    get root_path(ancienne: 1)
    follow_redirect! while response.redirect?
    assert_select "[data-testid=impersonation-tab]"

    patch "/api/v1/impersonation/banner", as: :json, headers: ecran
    assert_equal false, corps["collapsed"]
    get "/api/v1/me"
    assert_equal false, corps.dig("me", "impersonation", "collapsed")

    patch "/api/v1/impersonation/banner", as: :json, headers: jeton(@cible)
    assert_response :forbidden
  end

  test "le journal et la recherche sont de l'écran : un jeton network reçoit 403, l'écran une recherche bornée" do
    get "/api/v1/network/impersonations", params: { q: @cible.email_address }, headers: jeton
    assert_response :forbidden
    assert_equal "screen_only", corps.dig("error", "code")
    assert_nil corps["impersonations"]

    sign_in_as @superadmin
    get "/api/v1/network/impersonations", params: { q: @cible.email_address }
    assert_response :success
    assert_equal [ @cible.id ], corps.dig("impersonations", "results").map { |r| r["user_id"] }.uniq
    assert_equal 50, corps.dig("impersonations", "results_max")
  end

  # Le message de la v1 suit l'écran que le geste recharge : la page de l'app
  # le reçoit une fois (méta lue par `MessageDeNavigation`), échappé.
  # Une barre oblique inverse dans un nom ne devient pas une référence arrière
  # (barre oblique inverse puis accent grave) qui recopierait la tête de la page dans l'attribut.
  test "un nom avec des barres obliques inverses passe tel quel dans le message de la page" do
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    @cible.update!(first_name: "Noe \\` x", last_name: "Dupont")
    sign_in_as @superadmin
    demarrer
    delete "/api/v1/impersonation", as: :json, headers: ecran
    message, target = corps.values_at("message", "redirect")
    assert_includes message, "Noe \\` x"

    get target
    doc = Nokogiri::HTML(response.body)
    assert_equal message, doc.at_css('meta[name="flash-notice"]')["content"]
    assert_equal 1, doc.css("title").size
  ensure
    SpaController.html_path = html_before
  end

  test "le message de sortie passe à la page de l'app rechargée, une seule fois" do
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    @cible.update!(first_name: %(Noé <b>"x"</b>), last_name: "Dupont")
    sign_in_as @superadmin
    demarrer
    delete "/api/v1/impersonation", as: :json, headers: ecran
    message, target = corps.values_at("message", "redirect")

    get target
    assert_response :success
    meta = Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')
    assert meta, "la page de l'app reçoit le message de sortie"
    assert_equal message, meta["content"]
    assert_not_includes response.body, "<b>", "le message est échappé"

    get target
    assert_not_includes response.body, "flash-notice", "le message ne se redit pas"
  ensure
    SpaController.html_path = html_before
  end

  # Michael 2026-12-15 : un membre NON ACTIF (rien qu'un accès à l'Espace Membre,
  # aucune adhésion d'équipe) doit aussi pouvoir être « pris ». Il n'apparaît
  # jamais dans la recherche par adhésion : il a sa propre liste, et son geste
  # ouvre l'Espace Membre par le jeton d'impersonation du portail.
  def membre_non_actif(nom: "Noah Lambert", email: "noah.lambert@exemple.org")
    member = Member.create!(email: email, name: nom, locale: "fr")
    MemberEnrollment.ensure_for!(member, @hub.id)
    member
  end

  test "un membre non actif est trouvé à part, avec ses hubs, et jamais un membre d'équipe" do
    noah = membre_non_actif
    sign_in_as @superadmin
    get "/api/v1/network/impersonations", params: { q: "lambert" }
    assert_response :success
    portal = corps.dig("impersonations", "portal_results")
    assert_equal [ noah.id ], portal.map { |r| r["member_id"] }
    assert_equal "Noah Lambert", portal.first["name"]
    assert_equal "noah.lambert@exemple.org", portal.first["email"]
    assert_equal [ @hub.name ], portal.first["hubs"].map { |h| h["name"] }
    assert_equal I18n.t("network.impersonation.role_portal"), portal.first["role_label"]
    assert_equal [], corps.dig("impersonations", "results")

    # La cible d'équipe (adhésion dans un hub) reste dans la liste par hub, pas ici.
    get "/api/v1/network/impersonations", params: { q: @cible.email_address }
    assert_equal [], corps.dig("impersonations", "portal_results")
    assert_not_empty corps.dig("impersonations", "results")
  end

  test "un compte sans aucune adhésion d'équipe compte comme membre non actif" do
    noah = membre_non_actif
    User.create!(email_address: noah.email, first_name: "Noah", last_name: "Lambert", password: "password", member: noah)
    sign_in_as @superadmin
    get "/api/v1/network/impersonations", params: { q: "lambert" }
    assert_equal [ noah.id ], corps.dig("impersonations", "portal_results").map { |r| r["member_id"] }
  end

  test "ouvrir l'Espace Membre d'un membre non actif : jeton du portail, trace sur sa fiche contact, session du portail en prise d'identité" do
    noah = membre_non_actif
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Noah", last_name: "Lambert", email: noah.email, member: noah)
    sign_in_as @superadmin

    assert_no_difference -> { ImpersonationSession.count } do
      post "/api/v1/network/impersonations/member_portal", params: { member_id: noah.id }, as: :json, headers: ecran
    end
    assert_response :created
    url = corps["redirect"]
    assert_match %r{\A/my/auth/verify\?token=}, url
    event = Event.where(action: "my_semisto.impersonated").order(:id).last
    assert_equal @superadmin, event.actor
    assert_equal noah.id, event.details["member_id"]
    assert_equal contact.id, event.details["contact_id"]

    # Le jeton ouvre le portail en prise d'identité (le marqueur du portail est posé).
    get url
    assert_response :redirect
    assert cookies[MySemistoSessionCookies::IMPERSONATION_COOKIE].present?
    assert cookies[MySemistoSessionCookies::SESSION_COOKIE].present?
  end

  test "ouvrir l'Espace Membre : refusé à un jeton Bearer, à un non-superadmin, à un membre d'équipe et à soi-même" do
    noah = membre_non_actif
    post "/api/v1/network/impersonations/member_portal", params: { member_id: noah.id }, as: :json, headers: jeton
    assert_response :forbidden
    assert_equal "screen_only", corps.dig("error", "code")

    sign_in_as @cible
    post "/api/v1/network/impersonations/member_portal", params: { member_id: noah.id }, as: :json, headers: ecran
    assert_response :forbidden

    sign_in_as @superadmin
    post "/api/v1/network/impersonations/member_portal", params: { member_id: @cible.member_id }, as: :json, headers: ecran
    assert_response :unprocessable_content
    assert_equal "has_team_access", corps.dig("error", "code")
    post "/api/v1/network/impersonations/member_portal", params: { member_id: @superadmin.member_id }, as: :json, headers: ecran
    assert_response :unprocessable_content
    assert_equal "not_self", corps.dig("error", "code")
  end
end
