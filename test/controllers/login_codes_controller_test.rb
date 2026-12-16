require "test_helper"

# ISC-1554→1562 — la connexion sans mot de passe, de bout en bout côté serveur :
# écran → demande → email → code ou lien → session.
class LoginCodesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    ActionMailer::Base.deliveries.clear
  end

  # Demande un lien comme le ferait l'écran, exécute le job d'envoi, et rend
  # [lien, code] lus DANS l'email reçu (le seul endroit où ils existent en clair).
  def demander_et_lire_email(email = @user.email_address)
    perform_enqueued_jobs { post login_code_path, params: { email_address: email } }
    mail = ActionMailer::Base.deliveries.last
    texte = mail.text_part.body.decoded
    [ texte[/token=([\w-]{40,})/, 1], texte[/^(\d{6})$/, 1] ]
  end

  # 2026-12-16 (Michael) — le code par email est la voie par défaut ; le mot
  # de passe est à un clic, et l'écran du mot de passe ramène au code.
  test "l'écran de connexion propose le code d'abord, et garde le mot de passe à un clic" do
    get new_session_path
    assert_response :success
    assert_select "form[action=?] input[name=email_address]", login_code_path
    assert_select "input[name=password]", 0
    assert_select "a[data-testid=password-entry][href=?]", new_session_path(with: "password")

    get new_session_path(with: "password")
    assert_select "input[name=password]", 1
    assert_select "a[data-testid=login-code-entry][href=?]", new_session_path, text: "Code par email"
    assert_select "a[data-testid=password-entry][aria-current=page]"
  end

  test "ISC-1554 — l'écran de demande s'affiche" do
    get new_login_code_path
    assert_response :success
    assert_select "form[action=?] input[name=email_address]", login_code_path
  end

  test "ISC-1555 — compte connu, inconnu ou IA : même redirection, même page ; seul le connu reçoit un email" do
    reponses = [ @user.email_address, "personne@example.com", User.nova.email_address ].map do |email|
      perform_enqueued_jobs { post login_code_path, params: { email_address: email } }
      redirection = response.location
      follow_redirect!
      [ redirection, css_select("[data-testid=login-code-sent]").text.gsub(email, "EMAIL").squish ]
    end

    assert_equal 1, reponses.uniq.size, "les trois réponses doivent être indiscernables : #{reponses.inspect}"
    assert_equal [ @user.email_address ], ActionMailer::Base.deliveries.flat_map(&:to)
  end

  # Relecture de sécurité (PR #1407) — la requête ne cherche même plus le compte :
  # elle enfile TOUJOURS le même job, avec l'adresse tapée, et c'est le job qui
  # décide. Même travail, donc même temps, que le compte existe ou non.
  test "ISC-1555 — la requête enfile le même job pour toute adresse, sans aucun secret" do
    [ @user.email_address, "personne@example.com", User.nova.email_address ].each do |email|
      assert_enqueued_with(job: LoginCodeDeliveryJob, args: [ email ]) do
        post login_code_path, params: { email_address: email.upcase }
      end
    end
    assert_equal 0, LoginCode.count, "le secret naît dans le job, pas dans la requête"
  end

  test "ISC-1555 — au-delà de 5 demandes par heure, rien ne part, et la réponse ne change pas" do
    6.times { perform_enqueued_jobs { post login_code_path, params: { email_address: @user.email_address } } }

    assert_equal LoginCode::MAX_PER_HOUR, ActionMailer::Base.deliveries.size
    assert_redirected_to code_login_code_path
  end

  test "ISC-1556 — l'email porte le lien ET le code, en texte comme en HTML" do
    perform_enqueued_jobs { post login_code_path, params: { email_address: @user.email_address } }
    mail = ActionMailer::Base.deliveries.last
    texte = mail.text_part.body.decoded
    html = mail.html_part.body.decoded
    code = texte[/^(\d{6})$/, 1]
    lien = texte[%r{https?://\S+/login_code\?token=[\w-]{40,}}]

    assert code, "code à 6 chiffres absent du texte : #{texte}"
    assert lien, "lien absent du texte : #{texte}"
    assert_includes html, code
    assert_includes html, lien
    assert_includes mail.subject, code
    assert_includes texte, "2\u00a0heures"
  end

  test "ISC-1557 — le GET du lien ne consomme rien : un scanner peut le suivre autant qu'il veut" do
    lien, = demander_et_lire_email

    3.times do
      get login_code_path(token: lien)
      assert_response :success
      assert_select "form[action=?][method=post] input[type=hidden][name=token][value=?]", redeem_login_code_path, lien
      assert_select "form[action=?][method=post] button", redeem_login_code_path, text: "Me connecter"
    end
    assert_nil cookies[:session_id].presence, "un GET ne connecte jamais"
    assert_nil LoginCode.last.consumed_at

    post redeem_login_code_path, params: { token: lien }
    assert_redirected_to accueil_path
    assert cookies[:session_id].present?
  end

  test "ISC-1558 — le lien ne sert qu'une fois ; le second passage dit qu'il est mort" do
    lien, = demander_et_lire_email
    post redeem_login_code_path, params: { token: lien }
    assert_redirected_to accueil_path

    delete session_path
    post redeem_login_code_path, params: { token: lien }
    assert_redirected_to new_login_code_path
    get login_code_path(token: lien)
    assert_select "h1", text: "Ce lien ne marche plus"
  end

  test "ISC-1559 — un lien vieux de plus de 2 heures est mort" do
    lien, = demander_et_lire_email
    travel 121.minutes do
      post redeem_login_code_path, params: { token: lien }
      assert_redirected_to new_login_code_path
      assert_nil cookies[:session_id].presence
    end
  end

  test "ISC-1554 — le code connecte (la voie PWA), depuis l'adresse gardée en session" do
    _, code = demander_et_lire_email
    get code_login_code_path
    assert_select "input[type=hidden][name=email_address][value=?]", @user.email_address
    assert_select "input[name=code][autocomplete=one-time-code][inputmode=numeric]"

    post code_login_code_path, params: { code: code }
    assert_redirected_to accueil_path
    assert cookies[:session_id].present?
  end

  test "ISC-1554 — le code marche aussi sans session (l'app relancée) si l'on redonne l'adresse" do
    _, code = demander_et_lire_email
    reset!

    get code_login_code_path
    assert_select "input[type=email][name=email_address]"
    post code_login_code_path, params: { email_address: @user.email_address, code: code }
    assert_redirected_to accueil_path
  end

  test "ISC-1560 — cinq mauvais codes, et le bon ne passe plus" do
    _, code = demander_et_lire_email
    faux = code == "000000" ? "111111" : "000000"

    LoginCode::MAX_ATTEMPTS.times do
      post code_login_code_path, params: { code: faux }
      assert_redirected_to code_login_code_path
    end
    post code_login_code_path, params: { code: code }
    assert_redirected_to code_login_code_path
    assert_nil cookies[:session_id].presence
    follow_redirect!
    assert_select "#alert", text: /n'est pas bon, ou il a expiré/
  end

  test "ISC-1561 — une IA ne reçoit rien et ne se connecte pas" do
    nova = User.nova
    perform_enqueued_jobs { post login_code_path, params: { email_address: nova.email_address } }
    assert_empty ActionMailer::Base.deliveries
    assert_equal 0, nova.login_codes.count

    post code_login_code_path, params: { email_address: nova.email_address, code: "123456" }
    assert_redirected_to code_login_code_path
    assert_nil cookies[:session_id].presence
  end

  test "ISC-1562 — après le code, on revient là où l'on allait" do
    get hub_settings_people_path # page protégée → pose return_to et renvoie vers la connexion
    assert_redirected_to new_session_path

    _, code = demander_et_lire_email
    post code_login_code_path, params: { code: code }
    assert_redirected_to hub_settings_people_url
  end

  test "ISC-1562 — après le lien ouvert dans le même navigateur, on revient là où l'on allait" do
    get hub_settings_people_path
    lien, = demander_et_lire_email
    post redeem_login_code_path, params: { token: lien }
    assert_redirected_to hub_settings_people_url
  end

  test "« Je n'ai rien reçu » garde l'adresse, « Changer d'adresse » la vide" do
    post login_code_path, params: { email_address: @user.email_address }

    get new_login_code_path
    assert_select "input[name=email_address][value=?]", @user.email_address
    get new_login_code_path(email_address: "")
    assert_select "input[name=email_address]" do |champs|
      assert_equal "", champs.first["value"].to_s
    end
  end

  # Relecture de sécurité (PR #1407) — un jeton dans le CHEMIN s'écrit en clair
  # dans `Started GET …` et dans les journaux du proxy. En paramètre de requête,
  # `filtered_path` le masque (`:token` est dans `filter_parameters`).
  test "ISC-1557 — le jeton du lien n'apparaît pas dans le chemin journalisé" do
    perform_enqueued_jobs { post login_code_path, params: { email_address: @user.email_address } }
    texte = ActionMailer::Base.deliveries.last.text_part.body.decoded
    url = texte[%r{https?://\S+/login_code\S*}]
    jeton = url[/[\w-]{40,}/]

    get URI(url).request_uri
    assert_response :success
    assert_not_includes request.filtered_path, jeton
    assert_includes request.filtered_path, "[FILTERED]"
  end

  # Relecture de sécurité (PR #1407) — deux `rate_limit` sans `name:` partagent
  # la clé `rate-limit:login_codes:<ip>` (actionpack 8.1) : dix demandes de lien
  # épuisaient aussi la saisie du code, et inversement.
  test "la garde par IP : dix demandes, la onzième attend — et la saisie du code a son propre compteur" do
    LoginCode::Throttle.backend = ActiveSupport::Cache::MemoryStore.new
    10.times do
      post login_code_path, params: { email_address: "personne@example.com" }
      assert_redirected_to code_login_code_path
    end

    post code_login_code_path, params: { email_address: "personne@example.com", code: "123456" }
    follow_redirect!
    assert_select "#alert", text: /n'est pas bon/, message: "la saisie du code ne doit pas hériter du compteur de la demande"

    post login_code_path, params: { email_address: "personne@example.com" }
    follow_redirect!
    assert_select "#alert", text: /Trop de tentatives/
  ensure
    LoginCode::Throttle.backend = nil
  end

  test "une adresse vide ne part nulle part" do
    post login_code_path, params: { email_address: "  " }
    assert_redirected_to new_login_code_path
    assert_enqueued_jobs 0
  end
end
