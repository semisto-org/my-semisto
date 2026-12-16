require "test_helper"

# 2026-12-16 (Michael) — une seule porte, my.semisto.org, pour tout le monde,
# membre ou non, par mot de passe OU par code à usage unique. Le cas d'origine :
# Florine, bénévole membre de l'ASBL sans compte de l'app, tapait son adresse
# sur l'écran de connexion et ne recevait jamais rien.
class SingleSignInDoorTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    ActionMailer::Base.deliveries.clear
    @membre = Member.create!(email: "benevole@exemple.org", name: "Florence Bénévole")
    hubs(:wallonie).member_enrollments.create!(member: @membre, membership_type: "adherent")
    assert @membre.signs_in_on_its_own?
  end

  def cookie_du_portail = cookies[MySemistoSessionCookies::SESSION_COOKIE.to_s]

  def demander_code(email = @membre.email)
    perform_enqueued_jobs { post login_code_path, params: { email_address: email } }
    texte = ActionMailer::Base.deliveries.last.text_part.body.decoded
    [ texte[/token=([\w-]{40,})/, 1], texte[/^(\d{6})$/, 1] ]
  end

  test "un membre sans compte reçoit un code, et le code ouvre son espace membre" do
    _lien, code = demander_code
    assert_equal [ @membre.email ], ActionMailer::Base.deliveries.last.to
    assert_match "Florence", ActionMailer::Base.deliveries.last.text_part.body.decoded

    post code_login_code_path, params: { email_address: @membre.email, code: code }
    assert_redirected_to "/my"
    assert cookie_du_portail.present?, "la session du portail est posée"
    assert_nil cookies[:session_id].presence, "aucune session d'équipe pour un membre sans compte"
    assert_equal 1, @membre.login_codes.where.not(consumed_at: nil).count
  end

  test "le lien de l'email ouvre aussi son espace membre" do
    lien, = demander_code
    get login_code_path(token: lien)
    assert_response :success
    post redeem_login_code_path, params: { token: lien }
    assert_redirected_to "/my"
    assert cookie_du_portail.present?
  end

  test "un mauvais code ne connecte pas" do
    demander_code
    post code_login_code_path, params: { email_address: @membre.email, code: "000000" }
    assert_redirected_to code_login_code_path
    assert cookie_du_portail.blank?
  end

  test "un membre sans accès à son espace ne reçoit rien" do
    Member.create!(email: "ancien@exemple.org", name: "Ancien")
    perform_enqueued_jobs { post login_code_path, params: { email_address: "ancien@exemple.org" } }
    assert_empty ActionMailer::Base.deliveries
  end

  test "un membre qui a un compte passe par son compte, pas par sa fiche" do
    perform_enqueued_jobs { post login_code_path, params: { email_address: users(:one).email_address } }
    assert_equal 1, users(:one).login_codes.count
    assert_equal 0, LoginCode.where.not(member_id: nil).count
  end

  test "mot de passe oublié : le membre choisit un mot de passe, puis entre avec" do
    perform_enqueued_jobs { post passwords_path, params: { email_address: @membre.email } }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @membre.email ], mail.to
    token = mail.text_part.body.decoded[%r{/passwords/([^/\s]+)/edit}, 1]
    assert token.present?

    get edit_password_path(token)
    assert_response :success
    assert_select "#compte_adresse[value=?]", @membre.email

    patch password_path(token), params: { password: "jardin-foret-2027", password_confirmation: "jardin-foret-2027" }
    assert_redirected_to %r{/session/new\?.*with=password}
    assert @membre.reload.authenticate("jardin-foret-2027")

    post session_path, params: { email_address: @membre.email, password: "jardin-foret-2027" }
    assert_redirected_to "/my"
    assert cookie_du_portail.present?
  end

  test "un mot de passe vide ou différent de sa confirmation est refusé" do
    token = @membre.password_reset_token
    patch password_path(token), params: { password: "", password_confirmation: "" }
    assert_redirected_to edit_password_path(token)
    patch password_path(token), params: { password: "un", password_confirmation: "deux" }
    assert_redirected_to edit_password_path(token)
    assert_nil @membre.reload.password_digest
  end

  test "mauvais mot de passe, ou membre sans mot de passe : refus, sans session" do
    post session_path, params: { email_address: @membre.email, password: "nimporte" }
    assert_redirected_to %r{/session/new\?.*with=password}
    assert cookie_du_portail.blank?

    @membre.update!(password: "le-bon-mot")
    post session_path, params: { email_address: @membre.email, password: "pas-le-bon" }
    assert_redirected_to %r{/session/new\?.*with=password}
    assert cookie_du_portail.blank?
  end

  test "le jeton de mot de passe d'un membre n'ouvre jamais un compte, et inversement" do
    assert_nil User.find_by_password_reset_token(@membre.password_reset_token)
    assert_nil Member.find_by_password_reset_token(users(:one).password_reset_token)
  end

  test "l'ancienne entrée des membres mène à la porte unique" do
    get "/my/login"
    assert_redirected_to new_session_path
    get new_session_path
    assert_select "[data-testid=connexion-membre]", 0
  end
end
