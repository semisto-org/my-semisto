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

  test "the hubs table refuses a non-superadmin (plain hub admin)" do
    sign_in_plain_admin
    get network_hubs_path
    assert_redirected_to root_path
  end

  test "a superadmin sees the network hubs table" do
    sign_in_superadmin
    get network_hubs_path
    assert_response :success
    assert_select "[data-testid=network-hubs]"
    assert_select "[data-testid=hub-row]", minimum: 1
  end

  test "a non-superadmin cannot reach the new-hub form" do
    sign_in_plain_admin
    get new_network_hub_path
    assert_redirected_to root_path
  end

  # --- Création de hub (provisioning, ISC-237) -------------------------------

  test "a superadmin provisions a turnkey hub and invites the initial admin" do
    sign_in_superadmin
    assert_difference([ "Hub.count", "User.count" ], 1) do
      assert_enqueued_emails 1 do
        post network_hubs_path, params: { hub: {
          name: "Semisto Occitanie", slug: "semisto-occitanie", default_locale: "fr",
          country: "FR", currency: "EUR", admin_email: "oc-admin@example.com", admin_name: "Léa"
        } }
      end
    end
    hub = Hub.find_by!(slug: "semisto-occitanie")
    assert_redirected_to network_hub_path(hub)
    assert_equal "hq", hub.hq_project.kind
    assert_equal Pole::CANONICAL_KEYS.size, hub.poles.count
    assert hub.memberships.find_by(user: User.find_by(email_address: "oc-admin@example.com")).admin?
  end

  test "an invalid creation (blank name) re-renders the form without a partial hub" do
    sign_in_superadmin
    assert_no_difference "Hub.count" do
      post network_hubs_path, params: { hub: { name: "", admin_email: "x@example.com" } }
    end
    assert_response :unprocessable_content
  end

  # --- Fiche hub + stats (ISC-238) -------------------------------------------

  test "the hub page shows aggregate stats" do
    sign_in_superadmin
    get network_hub_path(@hub)
    assert_response :success
    assert_select "[data-testid=network-hub]"
    assert_select "[data-testid=stat-active-members]"
    assert_select "[data-testid=stat-active-projects]"
    assert_select "[data-testid=stat-recordings-30d]"
    assert_select "[data-testid=stat-nova-tokens]"
    assert_select "[data-testid=stat-storage]"
  end

  # --- Anti-contenu (ISC-241) ------------------------------------------------

  test "the network interface never exposes a hub's content (aggregates only)" do
    project = Project.create!(hub: @hub, name: "Projet interne", kind: "circle", creator: @user)
    Recording.compose!(bucket: project, creator: @user, recordable: MessageBoard.new, title: "SECRETRECORDINGTITLE")
    Contact.create!(hub: @hub, kind: "person", first_name: "SECRETCONTACTNAME")

    sign_in_superadmin

    get network_hubs_path
    assert_response :success
    assert_no_match(/SECRETRECORDINGTITLE/, response.body)
    assert_no_match(/SECRETCONTACTNAME/, response.body)

    get network_hub_path(@hub)
    assert_response :success
    assert_no_match(/SECRETRECORDINGTITLE/, response.body)
    assert_no_match(/SECRETCONTACTNAME/, response.body)
  end

  # --- Anti : aucune autre route de création (ISC-237) -----------------------

  test "no hub-creation route exists outside the governed superadmin surfaces" do
    creators = Rails.application.routes.routes.select do |r|
      d = r.defaults
      d[:action] == "create" && d[:controller].to_s.end_with?("hubs")
    end
    assert creators.any?, "the governed hub-creation routes must exist"
    controllers = creators.map { |r| r.defaults[:controller] }.uniq.sort
    assert_equal %w[api/v1/network/hubs network/hubs], controllers,
      "hubs are created ONLY via the network web surface and the network API — no other route"
  end
end
