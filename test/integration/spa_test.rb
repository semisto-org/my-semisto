require "test_helper"

# v2 — l'app React est servie sous /app, derrière la connexion.
class SpaTest < ActionDispatch::IntegrationTest
  setup do
    @previous_html = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
  end

  teardown { SpaController.html_path = @previous_html }

  test "sans session, /app renvoie vers la connexion" do
    get "/app"
    assert_redirected_to new_session_path
  end

  test "avec une session, toutes les adresses /app/* rendent le même HTML" do
    sign_in_as users(:one)
    [ "/app", "/app/", "/app/projects/12", "/app/academy/sessions/3.json" ].each do |path|
      get path
      assert_response :success, path
      assert_includes response.body, %(<div id="root"></div>), path
      assert_equal "no-cache", response.headers["Cache-Control"]
    end
  end

  test "sans build, la page le dit au lieu d'une erreur 500" do
    SpaController.html_path = Rails.root.join("tmp/absent/spa.html")
    sign_in_as users(:one)
    get "/app"
    assert_response :service_unavailable
    assert_includes response.body, "npm run build"
  end

  test "aucun HTML de l'app dans public/ : il passe toujours par la connexion" do
    html = Dir[Rails.root.join("public/app/**/*.html")]
    assert_empty html, "un HTML dans public/ est servi par le serveur statique SANS connexion (Vite l'écrit dans build/spa)"
    assert_equal Rails.root.join("build/spa/spa.html"), @previous_html
  end

  test "un fichier d'/app/assets absent répond 404, pas le HTML de l'app" do
    sign_in_as users(:one)
    get "/app/assets/index-ancien.js"
    assert_response :not_found
  end

  test "sur l'hôte dédié du portail membre, /app n'est pas l'app de l'équipe" do
    before = ENV.to_h.slice("CANONICAL_HOST", "MY_SEMISTO_HOST")
    ENV["CANONICAL_HOST"] = "app.semisto.org"
    ENV["MY_SEMISTO_HOST"] = "my.semisto.org"
    host! "my.semisto.org"
    get "/app"
    assert_not_includes response.body.to_s, %(<div id="root"></div>)
    assert_not_equal new_session_path, URI(response.location.to_s).path if response.redirect?
  ensure
    %w[CANONICAL_HOST MY_SEMISTO_HOST].each { |k| before.key?(k) ? ENV[k] = before[k] : ENV.delete(k) }
  end
end
