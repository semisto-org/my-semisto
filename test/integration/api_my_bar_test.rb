require "test_helper"

# v2 « My Bar » (GET /api/v1/my/bar), the summary of the bottom personal bar.
# What this bench freezes:
# - the task counts are those of « Mes tâches » (Ma journée, overdue, this
#   week), reminders and starred tasks included, all hubs merged;
# - the events are « Mon agenda » from today for seven days, nothing from a hub
#   I am not in, and nothing I neither attend nor organize;
# - next_event is today's first event not over: soon, then ongoing; an ended,
#   all-day, cancelled or tomorrow's event never is;
# - the video link only for an event the reader may open, and only while it can
#   be joined; /agenda carries it too;
# - hours_today is my hours of today in the current hub, null without projecto;
# - the portal session is refused; OpenAPI documents the path.
class ApiMyBarTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 1, 11, 15)
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me, time_tracking_enabled: true)
    @projet.project_memberships.create!(user: @me)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @me).root_recording
    @selected_list = Recording.compose!(bucket: @projet, creator: @me, parent: @todoset, recordable: Todolist.new, title: "Chantier")
    @agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    sign_in_as @me
  end

  teardown { travel_back }

  def read(headers: {})
    get "/api/v1/my/bar", headers: headers
    assert_response :success, response.body
    JSON.parse(response.body)["my_bar"]
  end

  def tache(title, due_on: nil, pour: @me, projet: @projet, liste: @selected_list)
    r = Recording.compose!(bucket: projet, creator: @me, parent: liste, recordable: Todo.new(due_on: due_on), title: title)
    TodoAssignment.create!(todo: r.recordable, user: pour, assigner: @me) if pour
    r
  end

  def evenement(title, debut:, fin: nil, participant: @me, projet: @projet, parent: @agenda, **attrs)
    entry = ScheduleEntry.new(starts_at: debut, ends_at: fin, **attrs)
    r = Recording.compose!(bucket: projet, creator: @me, parent: parent, title: title, recordable: entry)
    entry.schedule_entry_participants.create!(user: participant) if participant
    r
  end

  def a(hour, minute = 0, jour: Date.current) = jour.in_time_zone.change(hour: hour, min: minute)

  test "the task counts are those of Mes tâches: Ma journée, overdue, this week" do
    tache("En retard", due_on: Date.current - 1)
    tache("Aujourd'hui", due_on: Date.current)
    tache("Dans trois jours", due_on: Date.current + 3)
    tache("Plus tard", due_on: Date.current + 12)
    tache("Sans échéance")
    starred = tache("Étoilée", pour: nil)
    UpNextItem.toggle!(user: @me, recording: starred)
    PersonalReminder.create!(user: @me, hub: @hub, title: "Appeler la pépinière", due_on: Date.current)
    tache("Pas pour moi", due_on: Date.current, pour: @other_one)

    assert_equal({ "today" => 4, "overdue" => 1, "week" => 1 }, read["tasks"])

    # The same lines as the screen: every counted line is one « Mes tâches » returns.
    get "/api/v1/my/tasks"
    screen = JSON.parse(response.body)["my_tasks"]
    of_the_day = screen["taches"].count { |t| t["prioritaire"] || (t["due_on"] && Date.iso8601(t["due_on"]) <= Date.current) } +
              screen["rappels"].count { |r| r["due_on"] && Date.iso8601(r["due_on"]) <= Date.current }
    assert_equal of_the_day, read.dig("tasks", "today")
  end

  test "tasks from every hub of mine are merged" do
    elsewhere = hubs(:catalunya)
    project = Project.create!(hub: elsewhere, name: "Hort", kind: "circle", creator: @me)
    project.project_memberships.create!(user: @me)
    todoset = project.install_tool!(kind: "todoset", name: "Tasques", creator: @me).root_recording
    list = Recording.compose!(bucket: project, creator: @me, parent: todoset, recordable: Todolist.new, title: "Llista")
    tache("Ici", due_on: Date.current)
    tache("Là-bas", due_on: Date.current, projet: project, liste: list)

    assert_equal 2, read.dig("tasks", "today")
  end

  test "the events are mine, today and the next six days, never another hub's" do
    evenement("Aujourd'hui", debut: a(14))
    evenement("Dans six jours", debut: a(9, jour: Date.current + 6))
    evenement("Dans sept jours", debut: a(9, jour: Date.current + 7))
    evenement("Hier", debut: a(9, jour: Date.current - 1))
    evenement("Pas moi", debut: a(15), participant: @other_one)

    foreign = hubs(:catalunya)
    memberships(:one_catalunya).delete
    foreign.memberships.create!(user: @other_one, role: "admin")
    Current.set(user: @other_one, hub: foreign) do
      project = Project.create!(hub: foreign, name: "Ailleurs", kind: "circle", creator: @other_one)
      agenda = project.install_tool!(kind: "schedule", name: "Agenda", creator: @other_one).root_recording
      evenement("Autre hub", debut: a(16), projet: project, parent: agenda, participant: @me)
    end

    assert_equal [ "Aujourd'hui", "Dans six jours" ], read["events"].map { _1["title"] }
  end

  test "next_event: today's first event not over, soon before it starts, ongoing during it" do
    evenement("Ce matin", debut: a(9), fin: a(10))
    evenement("Terminée plus tôt", debut: a(10, 30), fin: a(12), meeting_ended_at: a(11))
    evenement("Toute la journée", debut: a(0), all_day: true)
    evenement("Annulée", debut: a(13), cancelled_at: Time.current)
    evenement("Demain", debut: a(9, jour: Date.current + 1))
    evenement("Coordination", debut: a(14), fin: a(15), location: "Les 4 Sources")

    following = read["next_event"]
    assert_equal "Coordination", following["title"]
    assert_equal "soon", following["state"]
    assert_equal "Les 4 Sources", following["location"]

    travel_to a(14, 30)
    assert_equal "ongoing", read.dig("next_event", "state")

    travel_to a(15, 1)
    assert_nil read["next_event"]
  end

  test "an event without an end lasts an hour" do
    evenement("Sans fin", debut: a(10, 30))
    assert_equal "ongoing", read.dig("next_event", "state")
    travel_to a(11, 31)
    assert_nil read["next_event"]
  end

  test "the video link only while the meeting can be joined, in the bar and in the agenda" do
    visio = evenement("Visio", debut: a(14), fin: a(15), location: "https://meet.exemple.org/abc-defg-hij")
    evenement("Sur place", debut: a(16), location: "Les 4 Sources")

    body = read
    assert_equal "https://meet.exemple.org/abc-defg-hij", body.dig("next_event", "video_url")
    assert_nil body["events"].find { _1["title"] == "Sur place" }["video_url"]

    get "/api/v1/agenda", params: { start: Date.current.iso8601, end: Date.current.iso8601 }
    agenda = JSON.parse(response.body)["agenda"]
    assert_equal "https://meet.exemple.org/abc-defg-hij", agenda["evenements"].find { _1["title"] == "Visio" }["video_url"]

    visio.recordable.update!(meeting_ended_at: Time.current)
    row = read["events"].find { _1["title"] == "Visio" }
    assert_nil row["video_url"]
    assert row["ended"]
  end

  test "no video link for an event the reader may not open (an Academy showcase session)" do
    memberships(:one_wallonie).update_column(:role, "member") # a hub admin opens the coordination
    type = @hub.training_types.create!(name: "Taille", website_url: "https://exemple.org/taille")
    session = Project.create!(hub: @hub, name: "Taille d'hiver", kind: "academy", academy_status: "planned", registration_mode: "closed",
                              creator: @other_one, access: "invite_only", training_type: type)
    session.project_memberships.create!(user: @other_one)
    calendar = Current.set(user: @other_one, hub: @hub) { session.install_tool!(kind: "schedule", name: "Calendrier", creator: @other_one).root_recording }
    r = Current.set(user: @other_one, hub: @hub) do
      evenement("Séance 1", debut: a(14), projet: session, parent: calendar, participant: @me,
                location: "https://meet.exemple.org/abc-defg-hij")
    end

    get "/api/v1/agenda", params: { start: Date.current.iso8601, end: Date.current.iso8601 }
    e = JSON.parse(response.body).dig("agenda", "evenements").find { _1["id"] == r.id }
    assert e, "the showcase session is in the agenda"
    assert_not e["openable"]
    assert_nil e["video_url"]
    assert_nil read.dig("next_event", "video_url")
  end

  test "a video link in the notes only for a projecto reader, on /my/bar and /agenda" do
    evenement("Visio dans les notes", debut: a(14), fin: a(15), location: "Les 4 Sources",
              notes: "<p>Lien : https://meet.exemple.org/notes-xyz</p>")
    agenda = lambda do |headers|
      get "/api/v1/agenda", params: { start: Date.current.iso8601, end: Date.current.iso8601 }, headers: headers
      assert_response :success
      JSON.parse(response.body).dig("agenda", "evenements").find { _1["title"] == "Visio dans les notes" }
    end

    # The screen session carries projecto: it reads the notes, like the meeting page.
    assert_equal "https://meet.exemple.org/notes-xyz", read.dig("next_event", "video_url")
    assert_equal "https://meet.exemple.org/notes-xyz", agenda.call({})["video_url"]

    token = ApiToken.create!(user: @me, hub: @hub, name: "test sans projecto", scopes: [ "academio" ])
    without = { "Authorization" => "Bearer #{token.raw_token}" }
    body = read(headers: without)
    assert_equal "Visio dans les notes", body.dig("next_event", "title")
    assert_nil body.dig("next_event", "video_url")
    assert_nil body["events"].find { _1["title"] == "Visio dans les notes" }["video_url"]
    assert_nil agenda.call(without)["video_url"]
  end

  test "without projecto, a link in the location still shows" do
    evenement("Visio au lieu", debut: a(14), fin: a(15), location: "https://meet.exemple.org/lieu")
    token = ApiToken.create!(user: @me, hub: @hub, name: "test sans projecto", scopes: [ "academio" ])
    assert_equal "https://meet.exemple.org/lieu", read(headers: { "Authorization" => "Bearer #{token.raw_token}" }).dig("next_event", "video_url")
  end

  test "hours_today: my hours of today in the current hub; null without projecto" do
    [ [ 2.5, Date.current ], [ 1, Date.current ], [ 4, Date.current - 1 ] ].each do |hours, day|
      Recording.compose!(bucket: @projet, creator: @me, parent: nil, title: "temps",
                         recordable: Timesheet.new(user: @me, hours: hours, billable: true, worked_on: day))
    end
    Recording.compose!(bucket: @projet, creator: @other_one, parent: nil, title: "temps",
                       recordable: Timesheet.new(user: @other_one, hours: 7, billable: true, worked_on: Date.current))

    assert_in_delta 3.5, read(headers: { "X-Hub-Id" => @hub.id.to_s })["hours_today"]
    # Another hub of mine has none of them: hours stay per hub, like « Mes heures ».
    assert_in_delta 0, read(headers: { "X-Hub-Id" => hubs(:catalunya).id.to_s })["hours_today"]

    token = ApiToken.create!(user: @me, hub: @hub, name: "test sans projecto", scopes: [ "academio" ])
    body = read(headers: { "Authorization" => "Bearer #{token.raw_token}" })
    assert_nil body["hours_today"]
  end

  test "the portal session is refused" do
    MySemisto::AuthThrottle.reset!
    member = Member.create!(email: "camille.portail@exemple.org", name: "Camille Portail", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    delete "/session" rescue nil
    cookies.delete("session_id")
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }

    get "/api/v1/my/bar"
    assert_response :forbidden
    assert_equal "member_session_only", JSON.parse(response.body).dig("error", "code")
  ensure
    MySemisto::AuthThrottle.reset!
  end

  test "OpenAPI documents the path" do
    spec = OpenapiGenerator.call
    assert spec["paths"].dig("/my/bar", "get", "summary").include?("next_event")
    assert_includes spec["paths"].dig("/agenda", "get", "summary"), "video_url"
  end
end
