require "test_helper"

# Weekly Academy 2026-12-16 (point 13) : le parcours d'inscription d'une session
# (`GET /api/v1/my/academy/sessions/:id/funnel`) : la page semisto.org qui
# renvoie vers SON formulaire, les visiteurs lus dans Plausible, les
# inscriptions comptées dans My Semisto. Aucun test n'appelle le réseau : les
# deux tuyaux sont remplacés par des doubles.
class ApiMyAcademySessionFunnelTest < ActionDispatch::IntegrationTest
  class FakeSite
    attr_reader :pages

    def initialize(pages) = @pages = pages
    def get(url) = pages[url]
  end

  class FakePlausible
    attr_reader :queries

    def initialize(&answer)
      @queries = []
      @answer = answer
    end

    def post_json(endpoint, body, key)
      @queries << { endpoint: endpoint, body: body.deep_stringify_keys, key: key }
      { "results" => @answer.call(body.deep_stringify_keys) }
    end
  end

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @type = @hub.training_types.create!(name: "Focus", color: "#EF4444")
    @session = Project.create!(hub: @hub, name: "Focus mars", kind: "academy", academy_status: "planned", registration_mode: "open",
                               creator: @me, access: "invite_only", max_participants: 12, training_type: @type)
    @session.project_memberships.create!(user: @me)
    @session.install_tool!(kind: "participant_list", name: "Formation", creator: @me) if @session.tools.find_by(kind: "participant_list").nil?
    @selected_list = @session.training_root
    @token = @selected_list.recordable.registration_token
    assert @token.present?
    sign_in_as @me
    post switch_hub_path(@hub)
    @previous_key = ENV["PLAUSIBLE_API_KEY"]
    Academio::SemistoOrgPage.reset!
  end

  teardown do
    ENV["PLAUSIBLE_API_KEY"] = @previous_key
    Plausible.transport = nil
    Academio::SemistoOrgPage.transport = nil
  end

  def site!(links: true)
    page = <<~HTML
      <link rel="alternate" hreflang="fr-BE" href="https://www.semisto.org/fr/formations/focus-jardin-foret">
      <link rel="alternate" hreflang="en" href="https://www.semisto.org/en/courses/focus-week">
      #{links ? %(<a href="https://app.semisto.org/inscription/#{@token}">S'inscrire</a>) : ""}
    HTML
    Academio::SemistoOrgPage.transport = FakeSite.new(
      "https://www.semisto.org/sitemap-index.xml" => "<sitemapindex><sitemap><loc>https://www.semisto.org/sitemap-0.xml</loc></sitemap></sitemapindex>",
      "https://www.semisto.org/sitemap-0.xml" => "<urlset><url><loc>https://www.semisto.org/fr/formations/focus-jardin-foret</loc></url>" \
                                                 "<url><loc>https://www.semisto.org/fr/a-propos</loc></url></urlset>",
      "https://www.semisto.org/fr/formations/focus-jardin-foret" => page
    )
  end

  def registrant!(name, source:, status: "registered")
    first_name, family = name.split(" ", 2)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: family, email: "#{name.parameterize}@exemple.org")
    Recording.compose!(bucket: @session, creator: @me, parent: @selected_list,
                       recordable: Participant.new(contact: contact, status: status, source: source), title: name)
  end

  def read
    get "/api/v1/my/academy/sessions/#{@selected_list.id}/funnel"
    assert_response :success
    JSON.parse(response.body)
  end

  test "sans clé Plausible : les inscriptions seules, sans appel" do
    ENV["PLAUSIBLE_API_KEY"] = nil
    Plausible.transport = FakePlausible.new { flunk "no Plausible call without a key" }
    registrant!("Ana Exemple", source: "form")
    registrant!("Ben Exemple", source: "manual")
    registrant!("Cloé Exemple", source: "form", status: "cancelled")
    f = read
    assert_equal false, f["configured"]
    assert_equal({ "total" => 2, "online" => 1 }, f["registrations"])
    assert_nil f["page"]
    assert_equal [], f["sources"]
  end

  test "la page qui renvoie vers le formulaire, ses traductions, les visiteurs et les sources" do
    ENV["PLAUSIBLE_API_KEY"] = "cle-test"
    site!
    registrant!("Ana Exemple", source: "form")
    no = FakePlausible.new do |body|
      filters = body["filters"]
      if filters.any? { |f| f[1] == "event:goal" }
        [ { "dimensions" => [ "Google" ], "metrics" => [ 1 ] } ]
      elsif body["dimensions"] == [ "visit:source" ]
        [ { "dimensions" => [ "Google" ], "metrics" => [ 7 ] }, { "dimensions" => [ "Direct / None" ], "metrics" => [ 3 ] } ]
      elsif filters.first[0] == "is"
        [ { "dimensions" => [], "metrics" => [ 120 ] } ]
      else
        [ { "dimensions" => [], "metrics" => [ 10 ] } ]
      end
    end
    Plausible.transport = no

    f = read
    assert f["configured"]
    assert_nil f["error"]
    assert_equal "https://www.semisto.org/fr/formations/focus-jardin-foret", f.dig("page", "url")
    assert_equal "link", f.dig("page", "found_by")
    assert_equal [ "/fr/formations/focus-jardin-foret", "/en/courses/focus-week" ], f.dig("page", "paths")
    assert_equal 120, f.dig("page", "visitors")
    assert_equal 10, f.dig("form", "visitors")
    assert_equal [ { "name" => "Google", "visitors" => 7, "registrations" => 1 },
                   { "name" => "Direct / None", "visitors" => 3, "registrations" => 0 } ], f["sources"]
    assert_equal({ "total" => 1, "online" => 1 }, f["registrations"])

    page = no.queries.find { |r| r[:body]["filters"].first[0] == "is" && r[:body]["filters"].first[1] == "event:page" }
    assert_equal [ "/fr/formations/focus-jardin-foret", "/en/courses/focus-week" ], page[:body]["filters"].first[2]
    form = no.queries.find { |r| r[:body]["filters"] == [ [ "contains", "event:page", [ @token ] ] ] && r[:body]["dimensions"].nil? }
    assert form, "the form step reads every page carrying the session token"
    assert(no.queries.all? { |r| r[:key] == "cle-test" && r[:body]["site_id"] == "semisto.org" })
    assert(no.queries.all? { |r| r[:endpoint] == "https://stats.semisto.org/api/v2/query" })
  end

  test "sans lien sur le site, la page du type d'activité fait foi" do
    ENV["PLAUSIBLE_API_KEY"] = "cle-test"
    site!(links: false)
    @type.update!(website_url: "https://www.semisto.org/fr/formations/focus-jardin-foret")
    Plausible.transport = FakePlausible.new { [] }
    f = read
    assert_equal "type", f.dig("page", "found_by")
    assert_equal 0, f.dig("page", "visitors")
  end

  test "Plausible muet : les inscriptions restent, l'erreur est dite" do
    ENV["PLAUSIBLE_API_KEY"] = "cle-test"
    site!
    Plausible.transport = Object.new.tap { |t| def t.post_json(*) = raise(Plausible::Error, "http_500") }
    f = read
    assert_equal "unavailable", f["error"]
    assert_equal({ "total" => 0, "online" => 0 }, f["registrations"])
  end

  test "même garde que l'onglet Inscrit·es : la session fermée d'un autre projet sort en 404" do
    other = Project.create!(hub: @hub, name: "Autre", kind: "academy", academy_status: "planned", creator: users(:two), access: "invite_only")
    other.install_tool!(kind: "participant_list", name: "Formation", creator: users(:two)) if other.tools.find_by(kind: "participant_list").nil?
    memberships(:one_wallonie).update_column(:role, "member")
    get "/api/v1/my/academy/sessions/#{other.training_root.id}/funnel"
    assert_response :not_found
  end
end
