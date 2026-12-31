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

  def restart_signed_out!
    visit rails_health_check_path
    begin
      page.driver.browser.manage.delete_all_cookies
    rescue StandardError
      nil
    end
  end

  # La demande passe par l'écran, l'envoi par le job — exécuté ici, dans le
  # processus du banc — et le lien comme le code sont LUS dans l'email reçu.
  def request_from_screen!
    restart_signed_out!
    visit new_session_path # 2026-12-16 — le code par email est la vue par défaut
    js_fill "email_address", @user.email_address
    js_submit "input[type=submit]"
    assert_selector "h1", text: I18n.t("ui.login_code.code_title"), wait: SERVER_WAIT

    perform_enqueued_jobs
    text = ActionMailer::Base.deliveries.last.text_part.body.decoded
    [ text[/token=([\w-]{40,})/, 1], text[/^(\d{6})$/, 1] ]
  end

  def assert_connected!
    # Un champ caché ne compte pas pour Capybara : on attend la sortie des écrans
    # d'authentification par le CHEMIN, avec le seuil partagé.
    assert_no_current_path %r{\A/(login_code|session)}, wait: SERVER_WAIT
    assert_no_selector "input[name=code]"
    assert_no_selector "input[name=password]"
  end

  MEASURE = <<~JS.freeze
    (() => {
      const d = document.documentElement
      const carte = document.querySelector('div.shadow-card')
      return { scroll: d.scrollWidth, client: d.clientWidth, viewport: window.innerWidth,
               carte_scroll: carte.scrollWidth, carte_client: carte.clientWidth }
    })()
  JS

  def assert_fits_at_390(screen)
    on_mobile do
      assert_selector "div.shadow-card", wait: SERVER_WAIT
      m = page.evaluate_script(MEASURE)
      assert_equal 390, m["viewport"], "l'émulation CDP n'a pas pris"
      assert_operator m["scroll"], :<=, m["client"], "#{screen} déborde à 390 px (#{m.inspect})"
      assert_operator m["carte_scroll"], :<=, m["carte_client"], "#{screen} : la carte déborde (#{m.inspect})"
    end
  end

  def grab(name)
    screenshot_responsive("login-code-#{name}") if ENV["CAPTURES"].present?
  end

  test "ISC-1554 — écran → email → code → connecté" do
    _, code = request_from_screen!
    assert code, "le code doit être dans l'email"
    assert_text @user.email_address

    js_fill "code", code
    js_submit "input[type=submit]"
    assert_connected!
  end

  test "ISC-1557 — lien → bouton → connecté, et le lien ne sert plus ensuite" do
    link, = request_from_screen!
    restart_signed_out!

    visit login_code_path(token: link)
    assert_selector "h1", text: I18n.t("ui.login_code.link_title"), wait: SERVER_WAIT
    assert_text @user.email_address
    js_click "[data-testid=login-code-redeem]"
    assert_connected!

    restart_signed_out!
    visit login_code_path(token: link)
    assert_selector "h1", text: I18n.t("ui.login_code.link_dead_title"), wait: SERVER_WAIT
  end

  test "ISC-1563 — les écrans tiennent à 390 px (et se capturent pour la PR)" do
    restart_signed_out!
    visit new_session_path
    assert_selector "[data-testid=password-entry]", wait: SERVER_WAIT
    assert_fits_at_390 "sessions/new"
    grab "1-connexion"

    visit new_login_code_path
    assert_fits_at_390 "login_codes/new"
    grab "2-demande"

    link, = request_from_screen!
    assert_fits_at_390 "login_codes/code"
    grab "3-code"

    restart_signed_out!
    visit login_code_path(token: link)
    assert_selector "h1", text: I18n.t("ui.login_code.link_title"), wait: SERVER_WAIT
    assert_fits_at_390 "login_codes/show"
    grab "4-lien"

    visit login_code_path(token: "x" * 43)
    assert_selector "h1", text: I18n.t("ui.login_code.link_dead_title"), wait: SERVER_WAIT
    assert_fits_at_390 "login_codes/dead"
    grab "5-lien-mort"
  end
end
