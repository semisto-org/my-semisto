require "test_helper"

# v2 (#376), the hub page (GET /api/v1/my/hubs/:id/page). What this bench freezes:
# - a member of the hub reads its four blocks, for ANY of their hubs (not only
#   the session's one);
# - a hub the person is not a member of is a 404, by any forged id;
# - the news is the latest « Nouvelle du mois » of THIS hub's HQ;
# - upcoming: at most 4 next events of this hub that the Agenda shows, never a
#   cancelled one, never one of a private project the person is not in, never
#   another hub's;
# - newcomers: recent enrollments in this hub, opted in to the directory, with
#   the commune and never the address; nothing for a viewer the directory
#   refuses;
# - admins: the hub's admins, human accounts;
# - an empty block is null; a token needs projecto; the member portal is refused.
# Fictional people only.
class ApiMyHubPageTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 2, 9, 0)
    @me = users(:one)
    @other = users(:two)
    @hub = hubs(:wallonie)
    @second = hubs(:catalunya)
    @elsewhere = Hub.create!(name: "Semisto Ailleurs", slug: "ailleurs-hub-page", currency: "EUR")
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    @agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    sign_in_as @me
  end

  teardown { travel_back }

  def body = JSON.parse(response.body)

  def read_page(hub = @hub)
    get "/api/v1/my/hubs/#{hub.id}/page"
    assert_response :success
    body["hub_page"]
  end

  def event!(title, day:, project: @project, parent: @agenda, **attrs)
    entry = ScheduleEntry.new(starts_at: day.in_time_zone.change(hour: 10), ends_at: day.in_time_zone.change(hour: 12), **attrs)
    Recording.compose!(bucket: project, creator: project.creator, parent: parent, title: title, recordable: entry)
  end

  def news!(title, body_html, hub: @hub)
    hq = hub.ensure_hq!(@me)
    board = (hq.tools.find_by(kind: "message_board") || hq.install_tool!(kind: "message_board", name: "Fil", creator: @me)).root_recording
    category = MessageCategory.find_by(bucket: hq, name: "Nouvelles du mois") || MessageCategory.append(hq, { name: "Nouvelles du mois" }, by: MessageCategory::SYSTEME)
    recording = Recording.compose!(bucket: hq, creator: @me, parent: board, recordable: Message.new(body: body_html), title: title)
    recording.recordable.categorize!(category)
    recording
  end

  def newcomer!(name, hub: @hub, ago: 5.days, visible: true, city: "Rue des Tilleuls 4, Namur")
    m = Member.create!(name: name, email: "#{name.parameterize}@exemple.org", city: city, visible_in_directory: visible)
    MemberEnrollment.create!(member: m, hub: hub, status: "active", joined_on: Date.current - ago)
    m
  end

  def enroll!(user = @me, hub = @hub)
    MemberEnrollment.find_or_create_by!(member: user.member, hub: hub) { _1.status = "active"; _1.joined_on = Date.new(2025, 1, 1) }
  end

  test "a member reads the four blocks of the hub" do
    enroll!
    news!("Décembre au verger", "<p>#{"La saison de plantation commence. " * 20}</p>")
    event!("Taille des fruitiers", day: Date.current + 3)
    newcomer!("Zoé Fictive")

    page = read_page
    assert_equal [ @hub.id, @hub.name ], page.values_at("id", "name")
    news = page["news"]
    assert_equal "Décembre au verger", news["title"]
    assert_equal "décembre", news["month"]
    assert news["lead"].start_with?("La saison de plantation commence.")
    assert_operator news["lead"].length, :<=, HubPage::LEAD_LENGTH
    assert_equal [ "Taille des fruitiers" ], page["upcoming"].map { _1["title"] }
    assert page["upcoming"].first["openable"]
    assert_nil page["upcoming"].first["pole"], "a transversal project has no pole chip"
    assert_equal [ { "name" => "Zoé Fictive", "role" => "Membre", "commune" => "Namur" } ], page["newcomers"].map { _1.slice("name", "role", "commune") }
    assert_includes page["admins"], { "id" => @me.id, "name" => @me.display_name, "me" => true }
  end

  test "any of my hubs, not only the session's one" do
    page = read_page(@second)
    assert_equal @second.id, page["id"]
  end

  test "a hub I am not a member of is a 404, whatever the id" do
    sign_in_as @other
    [ @second, @elsewhere ].each do |hub|
      get "/api/v1/my/hubs/#{hub.id}/page"
      assert_response :not_found
      assert_equal "not_found", body.dig("error", "code")
    end
    get "/api/v1/my/hubs/0/page"
    assert_response :not_found
  end

  test "the news is this hub's latest, never another hub's" do
    enroll!
    enroll!(@me, @second)
    news!("Novembre", "<p>Plus ancienne.</p>").update_columns(created_at: 3.weeks.ago)
    news!("Décembre", "<p>La dernière.</p>")
    news!("Nouvelles de Catalogne", "<p>Ailleurs.</p>", hub: @second)
    assert_equal "Décembre", read_page.dig("news", "title")
    assert_equal "Nouvelles de Catalogne", read_page(@second).dig("news", "title")
  end

  test "upcoming: four at most, in order, never cancelled, private or another hub's" do
    6.times { |i| event!("Rendez-vous #{i + 1}", day: Date.current + i + 1) }
    event!("Passé", day: Date.current - 2)
    event!("Annulé", day: Date.current + 1, cancelled_at: Time.current)
    # Private for me: a member who only reads their own projects (the Agenda's rule, `Project.readable_in_hub`).
    memberships(:one_wallonie).update_columns(role: "member", projects_access: "own")
    private_project = Project.create!(hub: @hub, name: "Chez les autres", kind: "circle", creator: @other, access: "invite_only")
    private_project.project_memberships.create!(user: @other)
    Current.set(user: @other, hub: @hub) do
      private_agenda = private_project.install_tool!(kind: "schedule", name: "Agenda", creator: @other).root_recording
      event!("Réunion privée", day: Date.current + 1, project: private_project, parent: private_agenda)
    end
    other_hub_project = Project.create!(hub: @second, name: "Huerta", kind: "circle", creator: @me)
    other_hub_project.project_memberships.create!(user: @me)
    other_hub_agenda = other_hub_project.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    event!("Rendez-vous en Catalogne", day: Date.current + 1, project: other_hub_project, parent: other_hub_agenda)

    assert_equal [ "Rendez-vous 1", "Rendez-vous 2", "Rendez-vous 3", "Rendez-vous 4" ], read_page["upcoming"].map { _1["title"] }
  end

  test "upcoming carries the pole of the project" do
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    @project.update!(pole: academy)
    event!("Atelier greffe", day: Date.current + 2)
    assert_equal({ "key" => "academy", "label" => "Academy" }, read_page["upcoming"].first["pole"])
  end

  test "newcomers: three at most, recent, in this hub, opted in, never the address" do
    enroll!
    newcomer!("Ancienne Fictive", ago: 90.days)
    newcomer!("Discrète Fictive", visible: false)
    newcomer!("Catalane Fictive", hub: @second)
    newcomer!("Première Fictive", ago: 30.days)
    newcomer!("Deuxième Fictive", ago: 20.days)
    newcomer!("Troisième Fictive", ago: 10.days)
    newcomer!("Quatrième Fictive", ago: 2.days, city: "Les 4 Sources, Yvoir")

    newcomers = read_page["newcomers"]
    assert_equal [ "Quatrième Fictive", "Troisième Fictive", "Deuxième Fictive" ], newcomers.map { _1["name"] }
    assert_equal "Yvoir", newcomers.first["commune"]
    refute_includes response.body, "Rue des Tilleuls"
    refute_includes response.body, "@exemple.org"
  end

  test "newcomers stay hidden from a viewer the directory refuses" do
    @me.member.member_enrollments.destroy_all
    newcomer!("Zoé Fictive")
    assert_nil read_page["newcomers"]
  end

  test "admins: the hub's admins, human accounts only" do
    Membership.find_by!(user: @other, hub: @hub).update!(role: "admin")
    robot = User.create!(email_address: "robot-hub@exemple.org", full_name: "Robot", kind: "ai", password: SecureRandom.hex(16))
    Membership.create!(user: robot, hub: @hub, role: "admin")
    admins = read_page["admins"]
    assert_equal [ @me.id, @other.id ].sort, admins.map { _1["id"] }.sort
    assert_equal({ @me.id => true, @other.id => false }, admins.to_h { [ _1["id"], _1["me"] ] })
  end

  test "empty blocks are null" do
    page = read_page(@second)
    assert_nil page["news"]
    assert_nil page["upcoming"]
    assert_nil page["newcomers"]
  end

  test "a token needs projecto for that hub; 401 without a session" do
    reset!
    get "/api/v1/my/hubs/#{@hub.id}/page"
    assert_response :unauthorized
    token = ApiToken.create!(user: @me, hub: @hub, name: "essai", scopes: [ "financio" ])
    get "/api/v1/my/hubs/#{@hub.id}/page", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
    token = ApiToken.create!(user: @me, hub: @hub, name: "essai projecto", scopes: [ "projecto" ])
    get "/api/v1/my/hubs/#{@second.id}/page", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
  end

  test "the member portal session is refused (team sessions only)" do
    reset!
    MySemisto::AuthThrottle.reset!
    member = Member.create!(email: "camille.portail-hub@exemple.org", name: "Camille Portail", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: 1.year.ago.to_date)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
    get "/api/v1/my/hubs/#{@hub.id}/page"
    assert_response :forbidden
    assert_equal "member_session_only", body.dig("error", "code")
  end
end
