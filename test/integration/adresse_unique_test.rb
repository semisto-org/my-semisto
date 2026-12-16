require "test_helper"

# Refonte, étape 8 (Michael, 2026-10-18 : « Je choisis my.semisto.org ») — une
# seule adresse. La bascule tient en un réglage : `CANONICAL_HOST=my.semisto.org`.
class AdresseUniqueTest < ActionDispatch::IntegrationTest
  setup do
    @avant = ENV.to_h.slice("CANONICAL_HOST", "MY_SEMISTO_HOST")
    MySemisto::AuthThrottle.reset!
  end

  teardown do
    %w[CANONICAL_HOST MY_SEMISTO_HOST].each { |k| @avant.key?(k) ? ENV[k] = @avant[k] : ENV.delete(k) }
    MySemisto::AuthThrottle.reset!
  end

  def basculer!
    ENV["CANONICAL_HOST"] = "my.semisto.org"
    ENV["MY_SEMISTO_HOST"] = "my.semisto.org"
    host! "my.semisto.org"
  end

  test "avant la bascule, my.semisto.org reste le site à part du portail" do
    ENV["CANONICAL_HOST"] = "app.semisto.org"
    ENV["MY_SEMISTO_HOST"] = "my.semisto.org"
    assert_equal "my.semisto.org", Adresse.portail_dedie
    assert Adresse.portail_dedie?("my.semisto.org")
  end

  test "après la bascule, my.semisto.org sert toute l'app, et le portail vit sous /my" do
    basculer!
    assert_nil Adresse.portail_dedie
    assert_nil MySemisto::Routing.dedicated_host

    user = users(:one)
    sign_in_as user
    get root_path(ancienne: 1)
    follow_redirect! while response.redirect?
    assert_response :success
    assert_select "[data-testid=cadre]"
    # Plus de catch-all du portail : un écran de l'app s'ouvre à sa place.
    get "/activity/feed"
    assert_response :success
    assert_equal "/activity/feed", request.path
  end

  test "les liens de l'ancien portail mènent sous /my, requête comprise" do
    basculer!
    get "/auth/verify", params: { token: "abc" }
    assert_redirected_to "/my/auth/verify?token=abc"
    get "/academy/42"
    assert_redirected_to "/my/academy/42"
    get "/directory"
    assert_redirected_to "/my/directory"
    get "/membership"
    assert_redirected_to "/my/membership"
  end

  test "le lien de connexion du portail, dans un mail, passe par /my une fois basculé" do
    basculer!
    assert_match %r{/my/auth/verify\?}, MySemisto::Routing.verify_url(token: "abc")
  end

  # 2026-12-16 — plus de porte à part : les membres entrent par le même écran.
  test "la page de connexion n'envoie plus les membres ailleurs" do
    get new_session_path
    assert_select "[data-testid=connexion-membre]", 0
  end

  test "un lien vers l'ancienne ou la nouvelle adresse est un lien interne" do
    assert_includes Adresse.hotes, "app.semisto.org"
    assert_includes Adresse.hotes, "my.semisto.org"
  end
end
