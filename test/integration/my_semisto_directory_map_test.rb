require "test_helper"

# 2026-11-04 — L'ANNUAIRE EN CARTE PAR COMMUNE (refonte « forêt comestible ») :
# l'en-tête des gens des forêts comestibles, une pastille par commune (jamais
# l'adresse) et, à côté, qui vit près de chez toi.
class MySemistoDirectoryMapTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @alice = member("Alice Martin", city: "Les 4 Sources, Yvoir", lat: 50.328, lng: 4.88)
    @bob = member("Bob Nguyen", city: "Namur", lat: 50.4674, lng: 4.872)
    @carla = member("Carla Dupont", city: "namur", lat: 50.4674, lng: 4.872)
    # Les points des communes, géocodés sur leur seul nom (hors requête).
    { "Yvoir" => [ 50.3214, 4.8789 ], "Namur" => [ 50.4628, 4.8682 ] }.each do |name, (lat, lng)|
      CommunePosition.create!(key: CommunePosition.key_of(name), name: name, latitude: lat, longitude: lng, geocoded_at: Time.current)
    end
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

  test "la carte v1 ne porte que la position de la commune : aucune coordonnée précise dans la page" do
    @alice.update!(latitude: 50.327891, longitude: 4.881234)
    @bob.update!(latitude: 50.466912, longitude: 4.867531)
    @carla.update!(latitude: 50.472345, longitude: 4.873456)
    sign_in_portal
    get "/my/directory"
    assert_response :success
    %w[50.327891 4.881234 50.466912 4.867531 50.472345 4.873456 50.3278 4.8812 50.4669 4.8675 50.4723 4.8734].each do |precise|
      assert_not_includes response.body, precise, "une coordonnée précise sort de l'annuaire v1"
    end
    positions = map_data.to_h { [ _1["name"], [ _1["lat"], _1["lng"] ] ] }
    assert_equal [ 50.32, 4.88 ], positions["Alice Martin"], "le point de la commune, pas celui d'Alice"
    # « Namur » et « namur » : une commune, une clé, une position, la même que dans l'API v2.
    assert_equal [ 50.46, 4.87 ], positions["Bob Nguyen"]
    assert_equal [ 50.46, 4.87 ], positions["Carla Dupont"]
    assert_equal MemberDirectory.municipality_positions[@bob.id], positions["Bob Nguyen"]
    assert_equal %w[namur namur], map_data.reject { _1["name"] == "Alice Martin" }.map { _1["place_key"] }
    root = css_select("[data-controller~=my-semisto-directory]").first
    assert_equal [ 50.32, 4.88 ], JSON.parse(root["data-my-semisto-directory-me-value"])
    assert_equal "yvoir", root["data-my-semisto-directory-me-place-key-value"]
  end

  test "la carte v1 : sans ville ou commune inconnue, pas d'épingle" do
    @bob.update!(city: "", latitude: 50.466912, longitude: 4.867531)
    @carla.update!(city: "Nulle-part-sur-Meuse", latitude: 50.472345, longitude: 4.873456)
    sign_in_portal
    get "/my/directory"
    assert_equal [ "Alice Martin" ], map_data.map { _1["name"] }
    assert_not_includes response.body, "50.466912"
    assert_not_includes response.body, "50.472345"
  end

  test "un membre situé : la carte sait d'où mesurer « Près de chez toi »" do
    sign_in_portal
    get "/my/directory"
    root = css_select("[data-controller~=my-semisto-directory]").first
    assert_equal [ 50.32, 4.88 ], JSON.parse(root["data-my-semisto-directory-me-value"]), "la commune, jamais la position précise"
    assert_equal "Yvoir", root["data-my-semisto-directory-me-place-value"]
    labels = JSON.parse(root["data-my-semisto-directory-labels-value"])
    assert_equal I18n.t("my_semisto.directory.places.near_title"), labels["near_title"]
    assert_equal I18n.t("my_semisto.directory.places.under_km"), labels["under_km"]
    assert_select "[data-testid=dir-map-hint]", 0
  end

  test "un membre sans commune est invité à compléter sa fiche" do
    @alice.update!(city: "", latitude: nil, longitude: nil)
    sign_in_portal
    get "/my/directory"
    root = css_select("[data-controller~=my-semisto-directory]").first
    assert_equal [], JSON.parse(root["data-my-semisto-directory-me-value"])
    assert_select "[data-testid=dir-map-hint] a[href='/profile']"
    assert_select ".dm-privacy", I18n.t("my_semisto.directory.map.privacy")
  end
end
