require "test_helper"

# v2 : « Réglages du hub › Général » en React (`/api/v1/my/hub/settings/overview`),
# le jumeau de l'accueil v1 `/hub_settings`. Ce que ce banc gèle :
# - admins du hub seulement ;
# - la navigation mène à cet accueil (`general` → `/app/hub/settings`) ;
# - l'état de chaque tuile, comme la v1, lu dans le hub courant seulement ;
#   ce qui attend un geste est marqué `attention`.
# Personnes fictives.
class ApiMyHubSettingsOverviewTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/hub/settings/overview".freeze

  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_by(user: @admin, hub: @hub).update!(role: "admin")
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def states = JSON.parse(response.body)["hub_settings_overview"]["states"]

  test "the navigation leads here, and the quiet states are said as in v1" do
    get URL
    assert_response :success
    entries = JSON.parse(response.body)["hub_settings_overview"]["navigation"].flat_map { _1["entries"] }.to_h { [ _1["key"], _1["url"] ] }
    assert_equal "/app/hub/settings", entries["general"]

    count = @hub.memberships.count
    assert_equal({ "text" => "#{count} personnes", "attention" => false }, states["personnes"])
    assert_equal "Français", states["language"]["text"]
    assert_equal "Éteint", states["welcome_screen"]["text"]
    assert_equal "Éteinte", states["google"]["text"]
    assert_nil states["debouches"], "nothing waits: no state"
    assert_nil states["marketplace"]
    assert_nil states["notebooks"]
  end

  test "what waits for a gesture is counted and marked; a draft alone is said without urgency" do
    WelcomeScreen.store!(@hub, true)
    GoogleCalendarSync.store!(@hub, true)
    MarketplaceListing.create!(hub: @hub, member: members(:two_member), kind: "product", title: "Figuier greffé",
                               price_semos: "1", donation_euros: "20", unit: "le figuier", stock: 5,
                               location_kind: "pickup", location: "Exempleville", forest_garden_pledge: true)
    @hub.notebooks.create!(title: "Brouillon", pdf: fixture_file_upload("document.pdf", "application/pdf"))

    get URL
    assert_equal "Allumé", states["welcome_screen"]["text"]
    assert_equal "Allumée", states["google"]["text"]
    assert_equal({ "text" => "1 annonce à relire", "attention" => true }, states["marketplace"])
    assert_equal({ "text" => "1 brouillon", "attention" => false }, states["notebooks"])

    @hub.notebooks.create!(title: "Les haies", proposed_by: members(:one_member))
    get URL
    assert_equal({ "text" => "1 proposition", "attention" => true }, states["notebooks"], "a proposal comes first")
  end

  test "another hub's work is not counted here" do
    other = hubs(:catalunya)
    other.notebooks.create!(title: "Ailleurs", proposed_by: members(:one_member))
    get URL
    assert_nil states["notebooks"]
  end

  test "hub admins only" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    get URL
    assert_response :forbidden
  end
end
