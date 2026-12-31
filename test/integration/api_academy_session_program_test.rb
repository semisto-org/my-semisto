require "test_helper"

# v2: the « Déroulement » tab (`GET /api/v1/my/academy/sessions/:id/program`), its
# moments (`/projects/:id/program_items`), and what participants read of it.
class ApiAcademySessionProgramTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @member = users(:two) # plain member, no grant
    @session = Project.create!(hub: @hub, name: "Focus sur mon jardin-forêt", kind: "academy", creator: @admin, access: "invite_only")
    [ @admin, @member ].each { |u| @session.project_memberships.create!(user: u) }
    @list = @session.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    @calendar = @session.install_tool!(kind: "schedule", name: "Calendrier", creator: @admin).root_recording
    @ada = @hub.contacts.create!(kind: "person", first_name: "Ada", last_name: "Exemple", email: "ada@exemple.org")
  end

  def connect!(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def class_session!(from, to, title: "Semaine", **attributes)
    entry = ScheduleEntry.new(starts_at: from, ends_at: to, **attributes)
    Recording.compose!(recordable: entry, title: title, bucket: @session, parent: @calendar, creator: @admin)
    entry
  end

  def body = JSON.parse(response.body)

  def read_program
    get "/api/v1/my/academy/sessions/#{@list.id}/program"
    assert_response :success
    body["academy_session_program"]
  end

  def add(**params) = post("/api/v1/projects/#{@session.id}/program_items", headers: ORIGIN, as: :json, params: { day: "2027-03-15", title: "Comprendre la forêt comestible" }.merge(params))

  test "a five-day séance gives five days, a cancelled one none" do
    entry = class_session!(Time.zone.local(2027, 3, 15), Time.zone.local(2027, 3, 19).end_of_day, all_day: true)
    entry.update!(day_program: "<p>Accueil à 8h30</p>")
    class_session!(Time.zone.local(2027, 3, 22, 9), Time.zone.local(2027, 3, 22, 17)).update_columns(cancelled_at: Time.current)
    connect!(@member)
    p = read_program
    assert_equal %w[2027-03-15 2027-03-16 2027-03-17 2027-03-18 2027-03-19], p["days"].map { |d| d["date"] }
    assert_equal [ "<p>Accueil à 8h30</p>", nil ], p["days"].first(2).map { |d| d["class_sessions"].sole["day_program_html"] }
    assert_equal [ true, false ], p.values_at("writable", "shared")
    assert_equal "/app/academy/sessions/#{@list.id}/program", p.dig("header", "tabs")[1]["url"]
  end

  test "a member of the session adds moments in any order, corrects one, removes it" do
    connect!(@member)
    add(starts: "14:00", ends: "17:00", title: "Visite", details: "<p>Bottes <strong>utiles</strong></p><script>x</script>", facilitator_ids: [ @ada.id ])
    assert_response :created
    id = body.dig("program_item", "id")
    add(starts: "08:30", title: "Accueil")
    add(title: "Comprendre")

    day = read_program["days"].sole
    assert_equal false, day["in_session"], "no séance covers this day"
    assert_equal %w[Comprendre Accueil Visite], day["items"].map { |i| i["title"] }
    visit = day["items"].last
    assert_equal [ [ @ada.display_name ], [ @ada.id ] ], visit.values_at("facilitators", "facilitator_ids")
    assert_includes visit["details_html"], "<strong>utiles</strong>"
    assert_not_includes visit["details_html"], "<script"

    patch "/api/v1/projects/#{@session.id}/program_items/#{id}", headers: ORIGIN, as: :json, params: { ends: "", title: "Visite guidée" }
    assert_response :success
    assert_equal [ "Visite guidée", "14:00", nil ], body["program_item"].values_at("title", "starts", "ends")
    assert_includes body.dig("program_item", "details_html"), "utiles"

    delete "/api/v1/projects/#{@session.id}/program_items/#{id}", headers: ORIGIN
    assert_response :no_content
    assert_equal 2, @session.session_program_items.count
  end

  test "a wrong moment is refused field by field" do
    connect!(@member)
    stranger = Hub.create!(name: "Ailleurs", slug: "ailleurs").contacts.create!(kind: "person", first_name: "Bob", last_name: "Exemple")
    { title: { title: " " }, day: { day: "" }, starts: { starts: "25:00" }, ends: { starts: "10:00", ends: "09:00" },
      facilitator_ids: { facilitator_ids: [ stranger.id ] } }.each do |field, params|
      add(**params)
      assert_response :unprocessable_content
      assert_equal [ field.to_s ], body.dig("error", "fields").keys
    end
    add(ends: "09:00")
    assert_equal [ "starts" ], body.dig("error", "fields").keys
    assert_equal 0, @session.session_program_items.count
  end

  test "a whole day follows when the dates move" do
    connect!(@member)
    add(starts: "09:00")
    add(starts: "11:00")
    post "/api/v1/projects/#{@session.id}/program/move_day", headers: ORIGIN, as: :json, params: { from: "2027-03-15", to: "2027-04-12" }
    assert_equal 2, body["moved"]
    assert_equal [ Date.new(2027, 4, 12) ], @session.session_program_items.distinct.pluck(:day)
    post "/api/v1/projects/#{@session.id}/program/move_day", headers: ORIGIN, as: :json, params: { from: "2027-04-12", to: "demain" }
    assert_response :unprocessable_content
  end

  test "someone outside the session reads and writes nothing; another session's moment stays out of reach" do
    other = Project.create!(hub: @hub, name: "Autre", kind: "academy", creator: @admin, access: "invite_only")
    item = other.session_program_items.create!(day: "2027-03-15", title: "Ailleurs")
    @session.project_memberships.find_by(user: @member).destroy!
    connect!(@member)
    get "/api/v1/my/academy/sessions/#{@list.id}/program"
    assert_response :not_found
    add
    assert_response :not_found

    connect!(@admin)
    patch "/api/v1/projects/#{@session.id}/program_items/#{item.id}", headers: ORIGIN, as: :json, params: { title: "Pris" }
    assert_response :not_found
    assert_equal "Ailleurs", item.reload.title
  end

  test "a reader gets no choice, no settings and no right to write" do
    json = AcademySessionProgramResource.call(Academio::PageSession.new(@list), Academio::SessionProgram.new(@session), writable: false)[:academy_session_program]
    assert_equal [ false, [], nil ], [ json[:writable], json[:facilitator_candidates], json.dig(:header, :settings) ]
  end

  test "participants read the programme once it is shared" do
    @session.session_program_items.create!(day: "2027-03-15", starts: "09:00", title: "Accueil", facilitator_ids: [ @ada.id ], details: "<p>Café</p>")
    assert_nil AcademySessionProgramResource.for_member(@session)

    connect!(@member)
    patch "/api/v1/projects/#{@session.id}/program", headers: ORIGIN, as: :json, params: { shared: true }
    assert_equal true, body.dig("program", "shared")
    shared = AcademySessionProgramResource.for_member(@session.reload)
    item = shared[:days].sole[:items].sole
    assert_equal [ "Accueil", "<p>Café</p>", [ @ada.display_name ] ], item.values_at(:title, :details_html, :facilitators)
    assert_not item.key?(:facilitator_ids)

    patch "/api/v1/projects/#{@session.id}/program", headers: ORIGIN, as: :json, params: {}
    assert_response :unprocessable_content
  end

  test "merging two contacts keeps who leads a moment" do
    item = @session.session_program_items.create!(day: "2027-03-15", title: "Accueil", facilitator_ids: [ @ada.id ])
    kept = @hub.contacts.create!(kind: "person", first_name: "Ada", last_name: "Exemple")
    kept.send(:reassign_list_ids!, @ada)
    assert_equal [ kept.id ], item.reload.facilitator_ids
  end
end
