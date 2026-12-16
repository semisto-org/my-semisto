require "test_helper"

# ISC-210.1→.7 + ISC-209/261/262 — socle + auth du portail My Semisto.
# Reprend le volet auth des comportements épinglés (plan §4) : routing dual,
# session à cookie DÉDIÉ, lien signé (anti-énumération, purposes, open-redirect),
# rate-limit, isolation stricte app↔portail, login/shell.
class MySemistoAuthTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  DEDICATED_HOST = "my.example.com".freeze

  setup do
    MySemisto::AuthThrottle.reset! # isolation inter-tests (store par-process)
    @member = members(:one_member) # email one@example.com, name "One"
  end

  teardown do
    ENV.delete("MY_SEMISTO_HOST")
    MySemisto::AuthThrottle.reset!
  end

  # ── Helpers ───────────────────────────────────────────────────────────────
  def on_dedicated_host!
    ENV["MY_SEMISTO_HOST"] = DEDICATED_HOST
    host! DEDICATED_HOST
  end

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  # ── Routing dual (ISC-210.1) ───────────────────────────────────────────────
  test "the dedicated host serves the portal login at the root path" do
    on_dedicated_host!
    get "/login"
    assert_response :success
    assert_match I18n.t("my_semisto.auth.subtitle"), response.body
  end

  test "the dedicated host serves the dashboard at / (guarded → portal login)" do
    on_dedicated_host!
    get root_path(ancienne: 1)
    assert_response :redirect
    assert_match %r{/login\z}, response.location
  end

  test "the /my prefix serves the portal off the dedicated host" do
    get "/my/login"
    assert_response :success
    assert_match I18n.t("my_semisto.auth.subtitle"), response.body
  end

  test "the dedicated host does NOT serve an internal route (redirects to root)" do
    on_dedicated_host!
    get "/activity" # route interne Projecto
    assert_redirected_to "/"
  end

  test "the dedicated host still serves the internal API (excluded from catch-all)" do
    on_dedicated_host!
    get "/api/v1/members" # sans token → l'API répond, elle ne redirige pas
    assert_response :unauthorized
  end

  # Refonte, étape 8 : sur l'hôte applicatif, l'ancien lien du portail mène
  # sous /my au lieu d'un 404 (adresse unique my.semisto.org).
  test "the app host sends the portal login at the root under /my" do
    get "/login" # host applicatif, MY_SEMISTO_HOST absent
    assert_redirected_to "/my/login"
  end

  # ── Anti-énumération (ISC-210.2) ───────────────────────────────────────────
  test "a known and an unknown email produce the exact same response" do
    post "/my/login", params: { email: "one@example.com" }
    known_status, known_location = response.status, response.location

    post "/my/login", params: { email: "nobody@example.com" }
    assert_equal known_status, response.status
    assert_equal known_location, response.location
    assert_redirected_to "/my/login"
  end

  test "a known email enqueues exactly one login email" do
    assert_enqueued_emails 1 do
      post "/my/login", params: { email: "one@example.com" }
    end
  end

  test "an unknown email enqueues no email" do
    assert_no_enqueued_emails do
      post "/my/login", params: { email: "ghost@example.com" }
    end
  end

  # ── ISC-209 — un User IA n'a pas de Member → aucun chemin de connexion ──────
  test "an AI user's email has no member and yields no login email" do
    User.create!(email_address: "ia@example.com", full_name: "IA", kind: "ai", password: SecureRandom.hex(16))
    assert_nil Member.find_by(email: "ia@example.com")

    assert_no_enqueued_emails do
      post "/my/login", params: { email: "ia@example.com" }
    end
    assert_redirected_to "/my/login" # réponse constante malgré tout
  end

  # ── Vérification du lien (ISC-210.6) ───────────────────────────────────────
  test "a valid token signs in and lands on the dashboard, which is the member home of the app" do
    sign_in_portal
    assert_redirected_to "/my"
    follow_redirect!
    assert_redirected_to "/app"
  end

  test "a valid token honours a safe redirect param" do
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member), redirect: "/academy" }
    assert_redirected_to "/my/academy"
  end

  test "a redirect param leaving the app falls back to the portal home" do
    [ "//evil.example", "/\\evil.example" ].each do |retour|
      get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member), redirect: retour }
      assert_redirected_to "/my", retour
    end
  end

  test "an expired token is rejected without a cookie" do
    expired = Rails.application.message_verifier(:member_login)
                   .generate({ member_id: @member.id }, purpose: :member_login, expires_in: -1.second)
    get "/my/auth/verify", params: { token: expired }
    assert_redirected_to "/my/login"
    follow_redirect!
    assert_match I18n.t("my_semisto.auth.invalid_link"), response.body

    get "/my" # pas de cookie posé
    assert_redirected_to "/my/login"
  end

  test "a garbage token is rejected without a cookie" do
    get "/my/auth/verify", params: { token: "not-a-real-token" }
    assert_redirected_to "/my/login"
    get "/my"
    assert_redirected_to "/my/login"
  end

  test "a token minted with a foreign purpose is rejected" do
    foreign = Rails.application.message_verifier(:member_login)
                   .generate({ member_id: @member.id }, purpose: :member_password_reset)
    get "/my/auth/verify", params: { token: foreign }
    assert_redirected_to "/my/login"
    get "/my"
    assert_redirected_to "/my/login"
  end

  test "an impersonation-purpose token IS accepted (issued in a later iteration)" do
    token = Rails.application.message_verifier(:member_login)
                 .generate({ member_id: @member.id }, purpose: :member_impersonation, expires_in: 5.minutes)
    get "/my/auth/verify", params: { token: token }
    assert_redirected_to "/my"
    get "/my"
    assert_redirected_to "/app" # interface unique : la prise d'identité ouvre l'app sur l'espace du membre
  end

  test "open-redirect targets fall back to the portal root" do
    %w[https://evil.com //evil.com].each do |bad|
      MySemisto::AuthThrottle.reset!
      get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member), redirect: bad }
      assert_redirected_to "/my"
    end
  end

  # ── Rate-limit (ISC-210.4) ─────────────────────────────────────────────────
  test "requests over the per-IP limit are throttled without sending mail" do
    assert_no_enqueued_emails do
      11.times { |i| post "/my/login", params: { email: "flood-#{i}@example.com" } }
    end
    assert_response :too_many_requests
  end

  test "requests over the per-email limit are throttled and cap the mail count" do
    assert_enqueued_emails 5 do
      6.times { post "/my/login", params: { email: "one@example.com" } }
    end
    assert_response :too_many_requests
  end

  # ── Isolation stricte (ISC-210.5 / ISC-209) ────────────────────────────────
  # Refonte, étape 2 — la connexion unique. Le cookie de l'app ne vaut toujours
  # PAS session du portail : il envoie au pont, qui vérifie avec l'auth de l'app.
  test "an app session cookie sends to the bridge, never straight in" do
    sign_in_as users(:one) # pose le cookie de session de l'app
    get "/my/directory"
    assert_redirected_to "/my/from-app?retour=%2Fmy%2Fdirectory"
    assert cookies[:my_semisto_session].blank?, "le portail ne s'ouvre pas sans passer le pont"
  end

  test "on the dedicated host an app session changes nothing: portal login" do
    sign_in_as users(:one)
    on_dedicated_host!
    get root_path(ancienne: 1)
    assert_redirected_to "/login"
  end

  # 2026-12-09 : la session du portail ouvre l'API de l'ESPACE MEMBRE (voir
  # api_member_session_test), jamais l'API d'équipe : refus nommé, pas une session.
  test "a portal cookie does NOT open the internal (team) API" do
    sign_in_portal # pose le cookie du portail
    get "/api/v1/members" # sans Bearer
    assert_response :forbidden
    assert_equal "member_session_only", JSON.parse(response.body).dig("error", "code")
    get "/api/v1/members", headers: { "Authorization" => "Bearer faux" }
    assert_response :unauthorized
  end

  # ── Logout (ISC-210.5) ─────────────────────────────────────────────────────
  test "logout without an app session purges the portal cookie" do
    sign_in_portal
    get "/my"
    assert_redirected_to "/app" # la session est ouverte : l'accueil, pas la porte

    delete "/my/logout"
    assert_redirected_to "/my/login"
    assert cookies[:my_semisto_session].blank?, "le cookie du portail doit être purgé"

    get "/my"
    assert_redirected_to "/my/login"
  end

  # Refonte, étape 2 — une seule connexion, une seule déconnexion : sans ça, le
  # pont rouvrirait aussitôt le portail qu'on vient de quitter.
  test "portal logout also closes the app session of this browser" do
    sign_in_as users(:one)  # cookie app
    sign_in_portal          # cookie portail
    sessions_avant = Session.count

    delete "/my/logout"
    assert_redirected_to "/my/login"
    assert cookies[:my_semisto_session].blank?
    assert cookies["session_id"].blank?, "la session de l'app se ferme avec"
    assert_equal sessions_avant - 1, Session.count

    get "/my"
    assert_redirected_to "/my/login"
  end

  # ── Écran Login parité (ISC-261) ───────────────────────────────────────────
  test "the login screen renders the parity labels" do
    get "/my/login"
    assert_response :success
    body = response.body
    assert_match I18n.t("my_semisto.auth.subtitle"), body
    assert_match I18n.t("my_semisto.auth.email_label"), body
    assert_match I18n.t("my_semisto.auth.email_hint"), body
    assert_match I18n.t("my_semisto.auth.submit"), body
    assert_match "forêts comestibles", body # tagline (apostrophe échappée par ERB)
    assert_select "input[type=email][required]"
  end

  # ── Shell portail (ISC-262) ────────────────────────────────────────────────
  # La barre du portail ne sert plus que là où le cadre ne s'allume pas : sur
  # l'hôte dédié (et pour un membre sans compte dans l'app).
  test "the authenticated shell renders the nav with a disabled Semos entry" do
    on_dedicated_host!
    get "/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
    get root_path(ancienne: 1)
    assert_response :success
    body = response.body
    assert_match I18n.t("my_semisto.nav.home"), body
    assert_match I18n.t("my_semisto.nav.academy"), body
    assert_match I18n.t("my_semisto.nav.semos"), body # « Mes Semos (bientôt) »
    assert_select "span.is-disabled[aria-disabled=true]" # Semos non cliquable
    assert_select "a[href=?]", "/academy"            # nav vraie (pas de lien mort)
    assert_select "form[action=?][method=post]", "/logout" # button_to DELETE
  end
end
