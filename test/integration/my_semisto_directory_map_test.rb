require "test_helper"

# 2026-11-04 — L'ANNUAIRE EN CARTE PAR COMMUNE (refonte « forêt comestible ») :
# l'en-tête des gens des forêts comestibles, une pastille par commune (jamais
# l'adresse) et, à côté, qui vit près de chez toi.
class MySemistoDirectoryMapTest < ActionDispatch::IntegrationTest
  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @alice = member("Alice Martin", city: "Les 4 Sources, Yvoir", lat: 50.328, lng: 4.88)
    @bob = member("Bob Nguyen", city: "Namur", lat: 50.4674, lng: 4.872)
    @carla = member("Carla Dupont", city: "namur", lat: 50.4674, lng: 4.872)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def member(name, city:, lat: nil, lng: nil)
    Member.create!(email: "#{name.parameterize}@example.com", name: name, locale: "fr", portal_enabled: true,
                   visible_in_directory: true, city: city, latitude: lat, longitude: lng, expertise: %w[greffe])
          .tap { |m| MemberEnrollment.create!(member: m, hub: @hub, status: "active") }
  end

  def sign_in_portal(member = @alice)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def map_data
    JSON.parse(css_select("script[data-my-semisto-directory-target=mapData]").first.text)
  end

  test "l'en-tête compte les membres et les communes, casse comprise" do
    sign_in_portal
    get "/my/directory"
    assert_select "[data-testid=dir-entete] h1", I18n.t("my_semisto.directory.hero_title")
    assert_select "[data-testid=dir-stat-members]", I18n.t("my_semisto.directory.stats.members", count: 3)
    assert_select "[data-testid=dir-stat-cities]", I18n.t("my_semisto.directory.stats.cities", count: 2)
  end

  test "chaque membre de la carte porte sa commune, jamais plus" do
    sign_in_portal
    get "/my/directory"
    alice = map_data.find { _1["name"] == "Alice Martin" }
    assert_equal "Yvoir", alice["place"]
    assert_includes alice["search"], "greffe"
    assert_equal %w[Namur namur], map_data.reject { _1["name"] == "Alice Martin" }.map { _1["place"] }
  end

  test "un membre situé : la carte sait d'où mesurer « Près de chez toi »" do
    sign_in_portal
    get "/my/directory"
    root = css_select("[data-controller~=my-semisto-directory]").first
    assert_equal [ 50.328, 4.88 ], JSON.parse(root["data-my-semisto-directory-me-value"])
    assert_equal "Yvoir", root["data-my-semisto-directory-me-place-value"]
    labels = JSON.parse(root["data-my-semisto-directory-labels-value"])
    assert_equal I18n.t("my_semisto.directory.places.near_title"), labels["near_title"]
    assert_select "[data-testid=dir-map-hint]", 0
  end

  test "un membre sans commune est invité à compléter sa fiche" do
    @alice.update!(city: "", latitude: nil, longitude: nil)
    sign_in_portal
    get "/my/directory"
    root = css_select("[data-controller~=my-semisto-directory]").first
    assert_equal [], JSON.parse(root["data-my-semisto-directory-me-value"])
    assert_select "[data-testid=dir-map-hint] a[href='/my/profile']"
    assert_select ".dm-privacy", I18n.t("my_semisto.directory.map.privacy")
  end
end
