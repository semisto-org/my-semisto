require "application_system_test_case"

# ISC-1554/1557/1563 — LA CONNEXION SANS MOT DE PASSE, DANS UN VRAI NAVIGATEUR.
#
# Les deux parcours de l'email :
#   · le CODE, recopié dans l'écran qui suit la demande — la voie de la PWA sur
#     iPhone/iPad, où le lien s'ouvrirait dans Safari ;
#   · le LIEN, dont le GET montre un bouton et dont le POST connecte.
#
# Puis la tenue à 390 px des quatre écrans (la mesure de `password_screens_test`,
# `scrollWidth ≤ clientWidth`), et les captures jointes à la PR quand
# CAPTURES=1.
class LoginCodeTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  setup do
    @user = users(:one)
    ActionMailer::Base.deliveries.clear
  end

  def repartir_deconnecte!
    visit rails_health_check_path
    begin
      page.driver.browser.manage.delete_all_cookies
    rescue StandardError
      nil
    end
  end

  # La demande passe par l'écran, l'envoi par le job — exécuté ici, dans le
  # processus du banc — et le lien comme le code sont LUS dans l'email reçu.
  def demander_depuis_l_ecran!
    repartir_deconnecte!
    visit new_session_path
    js_click "[data-testid=login-code-entry]"
    assert_selector "h1", text: I18n.t("ui.login_code.new_title"), wait: ATTENTE_SERVEUR
    js_fill "email_address", @user.email_address
    js_submit "input[type=submit]"
    assert_selector "h1", text: I18n.t("ui.login_code.code_title"), wait: ATTENTE_SERVEUR

    perform_enqueued_jobs
    texte = ActionMailer::Base.deliveries.last.text_part.body.decoded
    [ texte[/token=([\w-]{40,})/, 1], texte[/^(\d{6})$/, 1] ]
  end

  def assert_connecte!
    # Un champ caché ne compte pas pour Capybara : on attend la sortie des écrans
    # d'authentification par le CHEMIN, avec le seuil partagé.
    assert_no_current_path %r{\A/(login_code|session)}, wait: ATTENTE_SERVEUR
    assert_no_selector "input[name=code]"
    assert_no_selector "input[name=password]"
  end

  MESURE = <<~JS.freeze
    (() => {
      const d = document.documentElement
      const carte = document.querySelector('div.shadow-card')
      return { scroll: d.scrollWidth, client: d.clientWidth, viewport: window.innerWidth,
               carte_scroll: carte.scrollWidth, carte_client: carte.clientWidth }
    })()
  JS

  def assert_tient_a_390(ecran)
    en_mobile do
      assert_selector "div.shadow-card", wait: ATTENTE_SERVEUR
      m = page.evaluate_script(MESURE)
      assert_equal 390, m["viewport"], "l'émulation CDP n'a pas pris"
      assert_operator m["scroll"], :<=, m["client"], "#{ecran} déborde à 390 px (#{m.inspect})"
      assert_operator m["carte_scroll"], :<=, m["carte_client"], "#{ecran} : la carte déborde (#{m.inspect})"
    end
  end

  def capturer(nom)
    screenshot_responsive("login-code-#{nom}") if ENV["CAPTURES"].present?
  end

  test "ISC-1554 — écran → email → code → connecté" do
    _, code = demander_depuis_l_ecran!
    assert code, "le code doit être dans l'email"
    assert_text @user.email_address

    js_fill "code", code
    js_submit "input[type=submit]"
    assert_connecte!
  end

  test "ISC-1557 — lien → bouton → connecté, et le lien ne sert plus ensuite" do
    lien, = demander_depuis_l_ecran!
    repartir_deconnecte!

    visit login_code_path(token: lien)
    assert_selector "h1", text: I18n.t("ui.login_code.link_title"), wait: ATTENTE_SERVEUR
    assert_text @user.email_address
    js_click "[data-testid=login-code-redeem]"
    assert_connecte!

    repartir_deconnecte!
    visit login_code_path(token: lien)
    assert_selector "h1", text: I18n.t("ui.login_code.link_dead_title"), wait: ATTENTE_SERVEUR
  end

  test "ISC-1563 — les écrans tiennent à 390 px (et se capturent pour la PR)" do
    repartir_deconnecte!
    visit new_session_path
    assert_selector "[data-testid=login-code-entry]", wait: ATTENTE_SERVEUR
    assert_tient_a_390 "sessions/new"
    capturer "1-connexion"

    visit new_login_code_path
    assert_tient_a_390 "login_codes/new"
    capturer "2-demande"

    lien, = demander_depuis_l_ecran!
    assert_tient_a_390 "login_codes/code"
    capturer "3-code"

    repartir_deconnecte!
    visit login_code_path(token: lien)
    assert_selector "h1", text: I18n.t("ui.login_code.link_title"), wait: ATTENTE_SERVEUR
    assert_tient_a_390 "login_codes/show"
    capturer "4-lien"

    visit login_code_path(token: "x" * 43)
    assert_selector "h1", text: I18n.t("ui.login_code.link_dead_title"), wait: ATTENTE_SERVEUR
    assert_tient_a_390 "login_codes/dead"
    capturer "5-lien-mort"
  end
end
