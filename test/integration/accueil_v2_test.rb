require "test_helper"

# 2026-12-02 — sur v2.semisto.org, `/home` mène à l'accueil React.
class AccueilV2Test < ActionDispatch::IntegrationTest
  setup do
    @user = User.take
    post session_path, params: { email_address: @user.email_address, password: "password" }
  end

  teardown { ENV.delete("ACCUEIL_V2") }

  test "ACCUEIL_V2=1 envoie /home vers l'accueil React" do
    ENV["ACCUEIL_V2"] = "1"
    get accueil_path
    assert_redirected_to "/app"
  end

  test "sans ACCUEIL_V2, /home garde son comportement" do
    get accueil_path
    assert_response :redirect
    refute_equal "/app", URI(response.location).path
  end
end
