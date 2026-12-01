require "test_helper"

# v2 — l'app React est servie sous /app, derrière la connexion.
class SpaTest < ActionDispatch::IntegrationTest
  setup do
    @html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
  end

  teardown { SpaController.html_path = @html_avant }

  test "sans session, /app renvoie vers la connexion" do
    get "/app"
    assert_redirected_to new_session_path
  end

  test "avec une session, toutes les adresses /app/* rendent le même HTML" do
    sign_in_as users(:one)
    [ "/app", "/app/", "/app/projets/12", "/app/academy/sessions/3.json" ].each do |chemin|
      get chemin
      assert_response :success, chemin
      assert_includes response.body, %(<div id="root"></div>), chemin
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

  test "l'index public de /app n'existe pas : le HTML passe toujours par la connexion" do
    assert_not Rails.root.join("public/app/index.html").exist?,
               "public/app/index.html serait servi par le serveur statique SANS connexion (Vite doit sortir spa.html)"
  end
end
