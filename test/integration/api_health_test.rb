require "test_helper"

class ApiHealthTest < ActionDispatch::IntegrationTest
  test "GET /api/v1/health returns ok without authentication" do
    get "/api/v1/health"
    assert_response :success
    assert_equal "ok", JSON.parse(response.body)["status"]
  end

  # ISC-317 — la révision déployée est OBSERVABLE : le health expose le SHA du
  # build (SOURCE_COMMIT, posé par Coolify au conteneur), ce qui rend ISC-6
  # probeable (« version déployée == HEAD ») par un simple curl — sans SSH.
  test "health exposes the deployed revision when the build carries it" do
    previous = ENV["SOURCE_COMMIT"]
    ENV["SOURCE_COMMIT"] = "abc123def456"
    get "/api/v1/health"
    assert_equal "abc123def456", JSON.parse(response.body)["revision"]
  ensure
    ENV["SOURCE_COMMIT"] = previous
  end

  test "health gives the version of the deployed frontend, the one the page carries" do
    before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    get "/api/v1/health"
    version = JSON.parse(response.body)["frontend"]
    assert_match(/\A\h{12}\z/, version)
    assert_equal "no-store", response.headers["Cache-Control"]

    sign_in_as users(:one)
    get "/app"
    assert_select %(meta[name="app-version"][content="#{version}"])
  ensure
    SpaController.html_path = before
  end

  test "health gives no frontend version when the app is not built" do
    before = SpaController.html_path
    SpaController.html_path = Rails.root.join("tmp/absent/spa.html")
    get "/api/v1/health"
    assert_response :success
    assert_nil JSON.parse(response.body)["frontend"]
  ensure
    SpaController.html_path = before
  end

  test "health stays honest without a build revision (local, test)" do
    previous = ENV["SOURCE_COMMIT"]
    ENV["SOURCE_COMMIT"] = nil
    get "/api/v1/health"
    assert_nil JSON.parse(response.body)["revision"]
  ensure
    ENV["SOURCE_COMMIT"] = previous
  end
end
