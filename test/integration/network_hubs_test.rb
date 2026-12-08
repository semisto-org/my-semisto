require "test_helper"

# ISC-237/238/241 — interface réseau superadmin (web). Accès superadmin seul,
# création de hub (SEUL point de création, provisioning), stats agrégées, et
# garde anti-contenu (jamais le contenu d'un hub sur l'interface réseau).
class NetworkHubsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    User.nova # la coéquipière IA existe déjà en prod (seed) — isole le delta d'users au seul admin
  end

  def sign_in_superadmin
    @user.update!(superadmin: true)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def sign_in_plain_admin
    sign_in_as @user # admin de hub mais NON superadmin
    post switch_hub_path(@hub)
  end

  # --- Accès (ISC-237) -------------------------------------------------------
  # v2 : les écrans vivent dans l'app React (`/app/network/hubs`). Les anciennes
  # adresses redirigent, APRÈS la garde superadmin d'InterfaceController.

  test "the old hubs addresses refuse a non-superadmin (plain hub admin)" do
    sign_in_plain_admin
    [ network_root_path, network_hubs_path, new_network_hub_path, network_hub_path(@hub) ].each do |chemin|
      get chemin
      assert_redirected_to root_path, chemin
    end
  end

  test "a superadmin is sent to the React screens" do
    sign_in_superadmin
    get network_root_path
    assert_redirected_to "/app/network/hubs"
    get network_hubs_path
    assert_redirected_to "/app/network/hubs"
    get new_network_hub_path
    assert_redirected_to "/app/network/hubs/new"
    get network_hub_path(@hub)
    assert_redirected_to "/app/network/hubs/#{@hub.id}"
  end

  # --- Création de hub depuis l'écran (provisioning, ISC-237) -----------------

  test "a superadmin provisions a turnkey hub from the screen and invites the initial admin" do
    sign_in_superadmin
    assert_difference([ "Hub.count", "User.count" ], 1) do
      assert_enqueued_emails 1 do
        post "/api/v1/hubs", as: :json, headers: { "Origin" => "http://www.example.com" }, params: { hub: {
          name: "Semisto Occitanie", slug: "semisto-occitanie", default_locale: "fr",
          country: "FR", currency: "EUR", admin_email: "oc-admin@exemple.org", admin_name: "Léa"
        } }
      end
    end
    assert_response :created
    hub = Hub.find_by!(slug: "semisto-occitanie")
    assert_equal hub.id, response.parsed_body.dig("hub", "id")
    assert_equal "hq", hub.hq_project.kind
    assert_equal Pole::CANONICAL_KEYS.size, hub.poles.count
    assert hub.memberships.find_by(user: User.find_by(email_address: "oc-admin@exemple.org")).admin?
  end

  test "an invalid creation names the fields at fault and leaves no partial hub" do
    sign_in_superadmin
    ecran = { "Origin" => "http://www.example.com" }
    assert_no_difference "Hub.count" do
      post "/api/v1/hubs", as: :json, headers: ecran, params: { hub: { name: "", admin_email: "x@exemple.org" } }
    end
    assert_response :unprocessable_content
    assert_equal "invalid", response.parsed_body.dig("error", "code")
    assert_includes response.parsed_body.dig("error", "fields"), "name"

    assert_no_difference "Hub.count" do
      post "/api/v1/hubs", as: :json, headers: ecran, params: { hub: { name: "Semisto Test", admin_email: " " } }
    end
    assert_response :unprocessable_content
    assert_equal [ "admin_email" ], response.parsed_body.dig("error", "fields")
    assert_equal [ I18n.t("network.hubs.admin_email_required") ], response.parsed_body.dig("error", "messages")
  end

  test "a plain hub admin cannot provision a hub from the screen" do
    sign_in_plain_admin
    assert_no_difference "Hub.count" do
      post "/api/v1/hubs", as: :json, headers: { "Origin" => "http://www.example.com" },
                           params: { hub: { name: "Semisto X", admin_email: "x@exemple.org" } }
    end
    assert_response :forbidden
  end

  # --- Table + fiche (ISC-238) : ce que l'écran lit ----------------------------

  test "the screen reads the hubs table with aggregates and the GitHub state, never the token" do
    sign_in_superadmin
    get "/api/v1/hubs"
    assert_response :success
    body = response.parsed_body
    assert body["hubs"].any? { |h| h["id"] == @hub.id }
    assert_equal %w[configured repo], body["github"].keys.sort
    assert_equal GithubClient.repo, body.dig("github", "repo")

    get "/api/v1/hubs/#{@hub.id}"
    assert_response :success
    assert_equal %w[active_members active_projects nova_tokens recordings_last_30d storage_bytes],
                 response.parsed_body.dig("hub", "stats").keys.sort
  end

  # --- Anti-contenu (ISC-241) ------------------------------------------------

  test "the network screens never read a hub's content (aggregates only)" do
    project = Project.create!(hub: @hub, name: "Projet interne", kind: "circle", creator: @user)
    Recording.compose!(bucket: project, creator: @user, recordable: MessageBoard.new, title: "SECRETRECORDINGTITLE")
    Contact.create!(hub: @hub, kind: "person", first_name: "SECRETCONTACTNAME")

    sign_in_superadmin

    [ "/api/v1/hubs", "/api/v1/hubs/#{@hub.id}" ].each do |chemin|
      get chemin
      assert_response :success
      assert_no_match(/SECRETRECORDINGTITLE/, response.body)
      assert_no_match(/SECRETCONTACTNAME/, response.body)
    end
  end

  # --- Anti : aucune autre route de création (ISC-237) -----------------------

  test "no hub-creation route exists outside the governed superadmin surfaces" do
    creators = Rails.application.routes.routes.select do |r|
      d = r.defaults
      d[:action] == "create" && d[:controller].to_s.end_with?("hubs")
    end
    assert creators.any?, "the governed hub-creation routes must exist"
    controllers = creators.map { |r| r.defaults[:controller] }.uniq.sort
    assert_equal %w[api/v1/network/hubs], controllers,
      "hubs are created ONLY through the network API (the React screen uses it) : no other route"
  end
end
