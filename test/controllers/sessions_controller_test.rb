require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = User.take }

  test "new" do
    get new_session_path
    assert_response :success
  end

  test "create with valid credentials" do
    post session_path, params: { email_address: @user.email_address, password: "password" }

    assert_redirected_to accueil_path
    assert cookies[:session_id]
  end

  test "create with invalid credentials" do
    post session_path, params: { email_address: @user.email_address, password: "wrong" }

    assert_redirected_to %r{/session/new\?.*with=password}
    assert_nil cookies[:session_id]
  end

  # #1187 c — l'écran de connexion place son message DANS sa carte ; le layout en
  # posait un second, flottant, juste au-dessus. Le même texte s'affichait deux
  # fois sur chaque redirection vers cet écran — « instructions envoyées », « lien
  # renvoyé », identifiants refusés.
  test "un message n'apparaît qu'UNE fois sur l'écran de connexion" do
    post passwords_path, params: { email_address: @user.email_address }
    follow_redirect!

    assert_select "#notice", 1
    assert_select "[data-controller~=toast]", 0, "le layout ne double plus le message de la carte"
  end

  test "un refus d'identifiants n'apparaît qu'UNE fois" do
    post session_path, params: { email_address: @user.email_address, password: "wrong" }
    follow_redirect!

    assert_select "#alert", 1
    assert_select "[data-controller~=toast]", 0
  end

  test "destroy" do
    sign_in_as(User.take)

    delete session_path

    assert_redirected_to new_session_path
    assert_empty cookies[:session_id]
  end
end
