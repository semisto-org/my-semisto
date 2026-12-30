require "test_helper"

# Reporting › Canaux, the visitors and registrations by source (Michael,
# 2026-12-30): `GET /api/v1/my/academy/reporting/traffic_sources`. No test calls
# Plausible: its transport is a double.
class AcademioTrafficSourcesTest < ActionDispatch::IntegrationTest
  class FakePlausible
    attr_reader :bodies

    def initialize(visitors: [], campaigns: [], goals: [])
      @visitors, @campaigns, @goals = visitors, campaigns, goals
      @bodies = []
    end

    def post_json(_endpoint, body, _key)
      @bodies << body.deep_stringify_keys
      goal = @bodies.last["filters"].any? { |f| f[1] == "event:goal" }
      rows = goal ? @goals : (@bodies.last["dimensions"].one? ? @visitors : @campaigns)
      { "results" => rows.map { |*dimensions, count| { "dimensions" => dimensions, "metrics" => [ count ] } } }
    end
  end

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "academio") { |g| g.granted_by = @user }
    @list = session!("Greffe")
    @key_before = ENV["PLAUSIBLE_API_KEY"]
    ENV["PLAUSIBLE_API_KEY"] = "test-key"
    travel_to Time.zone.local(2026, 12, 30, 12)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  teardown do
    ENV["PLAUSIBLE_API_KEY"] = @key_before
    Plausible.transport = nil
  end

  def session!(name, hub: @hub)
    activity = Project.create!(hub: hub, name: name, kind: "academy", registration_mode: "open", academy_status: "planned", creator: @user)
    activity.project_memberships.create!(user: @user)
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    list.recordable.ensure_registration_token!
    list
  end

  def register!(name, source: "form", created_at: Time.current, list: @list, **attrs)
    contact = list.bucket.hub.contacts.create!(kind: "person", first_name: name, last_name: "Exemple", email: "#{name.downcase}@exemple.org")
    pa = Participant.new(contact: contact, status: "registered", source: source, **attrs)
    Recording.compose!(bucket: list.bucket, creator: @user, parent: list, recordable: pa, title: name)
    pa.update_columns(created_at: created_at)
    pa
  end

  def report
    get "/api/v1/my/academy/reporting/traffic_sources"
    assert_response :success
    JSON.parse(response.body)["academy_traffic_sources"]
  end

  test "sources with their campaigns and registrations; Stripe is no source" do
    Plausible.transport = FakePlausible.new(
      visitors: [ [ "Facebook", 30 ], [ "quefaire.be", 12 ], [ "checkout.stripe.com", 2 ] ],
      campaigns: [ [ "Facebook", "(not set)", 30 ], [ "quefaire.be", "greffe-2027", 9 ], [ "quefaire.be", "(not set)", 3 ] ],
      goals: [ [ "Facebook", "(not set)", 4 ], [ "quefaire.be", "greffe-2027", 2 ], [ "quefaire.be", "(not set)", 1 ], [ "checkout.stripe.com", "(not set)", 2 ] ]
    )
    r = report
    assert_equal [ { "name" => "Facebook", "visitors" => 30, "registrations" => 4, "campaigns" => [] },
                   { "name" => "quefaire.be", "visitors" => 12, "registrations" => 3,
                     "campaigns" => [ { "name" => "greffe-2027", "visitors" => 9, "registrations" => 2 } ] } ], r["sources"]
    assert_equal 2, r["payment_return_registrations"]
    assert_equal [ true, "2026-12-17", nil ], r.values_at("configured", "since", "error")
  end

  test "reads the course pages, and only the sessions of this hub, over the same period" do
    far = session!("Ailleurs", hub: hubs(:catalunya))
    @list.bucket.update!(status: "archived")
    Plausible.transport = fake = FakePlausible.new
    report
    mine, theirs = [ @list, far ].map { |l| l.recordable.registration_token }
    pages = fake.bodies.first["filters"].sole
    assert_equal [ "contains", "event:page" ], pages.first(2)
    assert_includes pages.last, "/fr/formations"
    assert_includes pages.last, mine
    goal = fake.bodies.last["filters"].find { |f| f[1] == "event:props:session" }
    assert_includes goal.last, mine
    assert_not_includes fake.bodies.to_json, theirs
    assert_equal [ [ "2026-12-17", "2026-12-30" ] ], fake.bodies.map { |b| b["date_range"] }.uniq
  end

  test "online registrations: forms sent since the tracking began, without companions" do
    Plausible.transport = FakePlausible.new
    ana = register!("Ana")
    register!("Ben", companion_of_participant: ana)
    register!("Cleo", source: "manual")
    register!("Dan", created_at: Time.zone.local(2026, 12, 10))
    register!("Eve", list: session!("Ailleurs", hub: hubs(:catalunya)))
    assert_equal 1, report["online_registrations"]
  end

  test "without a key nothing is called; when Plausible is down the error is said" do
    ENV["PLAUSIBLE_API_KEY"] = nil
    Plausible.transport = fake = FakePlausible.new
    assert_equal false, report["configured"]
    assert_empty fake.bodies

    ENV["PLAUSIBLE_API_KEY"] = "test-key"
    Plausible.transport = Object.new.tap { |t| def t.post_json(*) = raise(Plausible::Error, "http_500") }
    assert_equal [ "unavailable", [] ], report.values_at("error", "sources")
  end

  test "needs the academio grant" do
    InterfaceGrant.where(user: @user, interface: "academio").delete_all
    get "/api/v1/my/academy/reporting/traffic_sources"
    assert_response :forbidden
  end
end
