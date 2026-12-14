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
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @second = hubs(:catalunya)
    @ailleurs = Hub.create!(name: "Semisto Ailleurs", slug: "ailleurs-hub-page", currency: "EUR")
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    sign_in_as @moi
  end

  teardown { travel_back }

  def body = JSON.parse(response.body)

  def lire(hub = @hub)
    get "/api/v1/my/hubs/#{hub.id}/page"
    assert_response :success
    body["hub_page"]
  end

  def evenement(titre, jour:, projet: @projet, parent: @agenda, **attrs)
    entry = ScheduleEntry.new(starts_at: jour.in_time_zone.change(hour: 10), ends_at: jour.in_time_zone.change(hour: 12), **attrs)
    Recording.compose!(bucket: projet, creator: projet.creator, parent: parent, title: titre, recordable: entry)
  end

  def nouvelle(titre, corps, hub: @hub)
    qg = hub.ensure_hq!(@moi)
    board = (qg.tools.find_by(kind: "message_board") || qg.install_tool!(kind: "message_board", name: "Fil", creator: @moi)).root_recording
    cat = MessageCategory.find_by(bucket: qg, name: "Nouvelles du mois") || MessageCategory.append(qg, { name: "Nouvelles du mois" }, by: MessageCategory::SYSTEME)
    rec = Recording.compose!(bucket: qg, creator: @moi, parent: board, recordable: Message.new(body: corps), title: titre)
    rec.recordable.categorize!(cat)
    rec
  end

  def arrive(nom, hub: @hub, il_y_a: 5.days, visible: true, city: "Rue des Tilleuls 4, Namur")
    m = Member.create!(name: nom, email: "#{nom.parameterize}@exemple.org", city: city, visible_in_directory: visible)
    MemberEnrollment.create!(member: m, hub: hub, status: "active", joined_on: Date.current - il_y_a)
    m
  end

  def adherent!(user = @moi, hub = @hub)
    MemberEnrollment.find_or_create_by!(member: user.member, hub: hub) { _1.status = "active"; _1.joined_on = Date.new(2025, 1, 1) }
  end

  test "a member reads the four blocks of the hub" do
    adherent!
    nouvelle("Décembre au verger", "<p>#{"La saison de plantation commence. " * 20}</p>")
    evenement("Taille des fruitiers", jour: Date.current + 3)
    arrive("Zoé Fictive")

    page = lire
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
    assert_includes page["admins"], { "id" => @moi.id, "name" => @moi.display_name, "me" => true }
  end

  test "any of my hubs, not only the session's one" do
    page = lire(@second)
    assert_equal @second.id, page["id"]
  end

  test "a hub I am not a member of is a 404, whatever the id" do
    sign_in_as @autre
    [ @second, @ailleurs ].each do |hub|
      get "/api/v1/my/hubs/#{hub.id}/page"
      assert_response :not_found
      assert_equal "not_found", body.dig("error", "code")
    end
    get "/api/v1/my/hubs/0/page"
    assert_response :not_found
  end

  test "the news is this hub's latest, never another hub's" do
    adherent!
    adherent!(@moi, @second)
    nouvelle("Novembre", "<p>Plus ancienne.</p>").update_columns(created_at: 3.weeks.ago)
    nouvelle("Décembre", "<p>La dernière.</p>")
    nouvelle("Nouvelles de Catalogne", "<p>Ailleurs.</p>", hub: @second)
    assert_equal "Décembre", lire.dig("news", "title")
    assert_equal "Nouvelles de Catalogne", lire(@second).dig("news", "title")
  end

  test "upcoming: four at most, in order, never cancelled, private or another hub's" do
    6.times { |i| evenement("Rendez-vous #{i + 1}", jour: Date.current + i + 1) }
    evenement("Passé", jour: Date.current - 2)
    evenement("Annulé", jour: Date.current + 1, cancelled_at: Time.current)
    # Private for me: a member who only reads their own projects (the Agenda's rule, `Project.readable_in_hub`).
    memberships(:one_wallonie).update_columns(role: "member", projects_access: "own")
    prive = Project.create!(hub: @hub, name: "Chez les autres", kind: "circle", creator: @autre, access: "invite_only")
    prive.project_memberships.create!(user: @autre)
    Current.set(user: @autre, hub: @hub) do
      agenda_prive = prive.install_tool!(kind: "schedule", name: "Agenda", creator: @autre).root_recording
      evenement("Réunion privée", jour: Date.current + 1, projet: prive, parent: agenda_prive)
    end
    autre_hub = Project.create!(hub: @second, name: "Huerta", kind: "circle", creator: @moi)
    autre_hub.project_memberships.create!(user: @moi)
    agenda_catalogne = autre_hub.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    evenement("Rendez-vous en Catalogne", jour: Date.current + 1, projet: autre_hub, parent: agenda_catalogne)

    assert_equal [ "Rendez-vous 1", "Rendez-vous 2", "Rendez-vous 3", "Rendez-vous 4" ], lire["upcoming"].map { _1["title"] }
  end

  test "upcoming carries the pole of the project" do
    academy = @hub.poles.find_or_create_by!(canonical_key: "academy") { _1.label = "Academy" }
    academy.update!(enabled: true)
    @projet.update!(pole: academy)
    evenement("Atelier greffe", jour: Date.current + 2)
    assert_equal({ "key" => "academy", "label" => "Academy" }, lire["upcoming"].first["pole"])
  end

  test "newcomers: three at most, recent, in this hub, opted in, never the address" do
    adherent!
    arrive("Ancienne Fictive", il_y_a: 90.days)
    arrive("Discrète Fictive", visible: false)
    arrive("Catalane Fictive", hub: @second)
    arrive("Première Fictive", il_y_a: 30.days)
    arrive("Deuxième Fictive", il_y_a: 20.days)
    arrive("Troisième Fictive", il_y_a: 10.days)
    arrive("Quatrième Fictive", il_y_a: 2.days, city: "Les 4 Sources, Yvoir")

    nouveaux = lire["newcomers"]
    assert_equal [ "Quatrième Fictive", "Troisième Fictive", "Deuxième Fictive" ], nouveaux.map { _1["name"] }
    assert_equal "Yvoir", nouveaux.first["commune"]
    refute_includes response.body, "Rue des Tilleuls"
    refute_includes response.body, "@exemple.org"
  end

  test "newcomers stay hidden from a viewer the directory refuses" do
    @moi.member.member_enrollments.destroy_all
    arrive("Zoé Fictive")
    assert_nil lire["newcomers"]
  end

  test "admins: the hub's admins, human accounts only" do
    Membership.find_by!(user: @autre, hub: @hub).update!(role: "admin")
    robot = User.create!(email_address: "robot-hub@exemple.org", full_name: "Robot", kind: "ai", password: SecureRandom.hex(16))
    Membership.create!(user: robot, hub: @hub, role: "admin")
    admins = lire["admins"]
    assert_equal [ @moi.id, @autre.id ].sort, admins.map { _1["id"] }.sort
    assert_equal({ @moi.id => true, @autre.id => false }, admins.to_h { [ _1["id"], _1["me"] ] })
  end

  test "empty blocks are null" do
    page = lire(@second)
    assert_nil page["news"]
    assert_nil page["upcoming"]
    assert_nil page["newcomers"]
  end

  test "a token needs projecto for that hub; 401 without a session" do
    reset!
    get "/api/v1/my/hubs/#{@hub.id}/page"
    assert_response :unauthorized
    token = ApiToken.create!(user: @moi, hub: @hub, name: "essai", scopes: [ "financio" ])
    get "/api/v1/my/hubs/#{@hub.id}/page", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
    token = ApiToken.create!(user: @moi, hub: @hub, name: "essai projecto", scopes: [ "projecto" ])
    get "/api/v1/my/hubs/#{@second.id}/page", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
  end

  test "the member portal session is refused (team sessions only)" do
    reset!
    MySemisto::AuthThrottle.reset!
    membre = Member.create!(email: "camille.portail-hub@exemple.org", name: "Camille Portail", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: membre, hub: @hub, status: "active", joined_on: 1.year.ago.to_date)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(membre) }
    get "/api/v1/my/hubs/#{@hub.id}/page"
    assert_response :forbidden
    assert_equal "member_session_only", body.dig("error", "code")
  end
end
