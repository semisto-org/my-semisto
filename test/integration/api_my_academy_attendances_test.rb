require "test_helper"

# v2 : les présences d'une session Academy, la matrice
# (`GET /api/v1/my/academy/sessions/:id/attendance`, v1
# `participant_lists/attendances#show`) et le Jour J
# (`GET /api/v1/my/academy/sessions/:id/day-of`, v1 `participant_lists/day_of#show`).
# Les mêmes lectures que l'écran v1, la même garde (l'outil Formation : membre
# du projet, sans grant `academio`), rien d'une autre session ni d'un autre hub ;
# la bascule passe par le point existant `POST /participant_lists/:id/attendance/toggle`.
class ApiMyAcademyAttendancesTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    @session = session!("Concevoir sa forêt comestible")
    @selected_list = @session.training_root
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def session!(name, hub: @hub, membre: @me, kind: "academy")
    project = Project.create!(hub: hub, name: name, kind: kind, academy_status: "planned",
                             registration_mode: "closed", creator: @me, access: "invite_only")
    project.project_memberships.create!(user: membre)
    project.install_tool!(kind: "participant_list", name: "Formation", creator: @me) if project.tools.find_by(kind: "participant_list").nil?
    project
  end

  def seance!(project, day, heure: 9, journee: false, lieu: nil, annulee: false)
    calendar = project.tools.find_by(kind: "schedule")&.root_recording ||
                 project.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
    entry = ScheduleEntry.new(starts_at: day.in_time_zone.change(hour: heure), ends_at: day.in_time_zone.change(hour: 17),
                               all_day: journee, location: lieu)
    rec = Recording.compose!(bucket: project, creator: @me, parent: calendar, recordable: entry, title: "Séance")
    entry.update_columns(cancelled_at: Time.current) if annulee
    rec
  end

  def register!(first_name, status, liste: @selected_list, remarks: "", il_y_a: 0)
    contact = liste.bucket.hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Exemple", email: "#{first_name.downcase}@exemple.org")
    rec = Recording.compose!(bucket: liste.bucket, creator: @me, parent: liste,
                             recordable: Participant.new(contact: contact, status: status, source: "manual", remarks: remarks),
                             title: first_name)
    rec.update_columns(created_at: il_y_a.minutes.ago) if il_y_a.positive?
    rec
  end

  def matrix(id = @selected_list.id)
    get "/api/v1/my/academy/sessions/#{id}/attendance"
    assert_response :success
    JSON.parse(response.body).fetch("academy_presences")
  end

  def day_of(id = @selected_list.id, params = {})
    get "/api/v1/my/academy/sessions/#{id}/day-of", params: params
    assert_response :success
    JSON.parse(response.body).fetch("academy_jour_j")
  end

  test "la matrice : une colonne par séance datée non annulée, une ligne par inscription, trois états" do
    late = seance!(@session, Date.current + 7, journee: true)
    early = seance!(@session, Date.current - 7, heure: 14)
    seance!(@session, Date.current + 1, annulee: true)
    alice = register!("Alice", "confirmed", il_y_a: 30)
    bruno = register!("Bruno", "waitlist", il_y_a: 20)
    Attendance.create!(schedule_entry: early.recordable, participant: alice.recordable, present: true)
    Attendance.create!(schedule_entry: late.recordable, participant: alice.recordable, present: false)

    m = matrix
    assert_equal [ early.id, late.id ], m["class_sessions"].map { |s| s["id"] }, "chronologique, sans la séance annulée"
    assert_equal "14:00", m["class_sessions"].first["heure"]
    assert m["class_sessions"].last["journee"]
    assert_nil m["class_sessions"].last["heure"], "une journée entière n'a pas d'heure, comme la v1"
    assert_equal [ alice.id, bruno.id ], m["participants"].map { |p| p["id"] }, "par date d'inscription, liste d'attente comprise, comme la v1"
    assert_equal "Alice EXEMPLE", m["participants"].first["nom"]
    assert_equal [ %w[present absent], %w[unmarked unmarked] ], m["participants"].map { |p| p["checkboxes"] }
    s = m["session"]
    assert_equal [ @selected_list.id, @session.name, false ], s.values_at("id", "nom", "lecture")
    assert_equal "/app/academy/sessions/#{@selected_list.id}/day-of", s["day_of_url"]
    assert_equal "/api/v1/participant_lists/#{@selected_list.id}/attendance/toggle", s["toggle_url"]

    e = m["entete"]
    assert_equal @session.name, e.dig("session", "nom")
    assert_equal %w[overview program inscrits tasks workflow attendance feedbacks documents emails budget finances], e["onglets"].map { |o| o["cle"] }
    assert_equal "/app/academy/sessions/#{@selected_list.id}/attendance", e["onglets"].find { |o| o["cle"] == "attendance" }["url"]
    assert_equal "/app/academy/sessions/#{@selected_list.id}/settings", e["reglages"]
  end

  test "le bouton du jour mène au Jour J v2, sur la séance du jour" do
    class_session = seance!(@session, Date.current)
    get "/api/v1/my/academy/sessions/#{@selected_list.id}"
    assert_response :success
    assert_equal "/app/academy/sessions/#{@selected_list.id}/day-of?class=#{class_session.id}", JSON.parse(response.body).dig("academy_session", "session", "day_of")
    assert_equal "/app/academy/sessions/#{@selected_list.id}/day-of?class=#{class_session.id}", day_of.dig("entete", "session", "day_of")
  end

  test "une case basculée par le point existant se relit dans la matrice et au Jour J" do
    class_session = seance!(@session, Date.current)
    alice = register!("Alice", "registered")
    toggle = ->(expected) do
      post "/api/v1/participant_lists/#{@selected_list.id}/attendance/toggle", headers: ORIGIN,
           params: { schedule_entry_recording_id: class_session.id, participant_recording_id: alice.id }
      assert_response :success
      assert_equal expected, JSON.parse(response.body).dig("attendance", "present")
    end
    toggle.call(true)
    assert_equal [ "present" ], matrix["participants"].first["checkboxes"]
    assert day_of["personnes"].first["arrived"]
    assert_equal 1, day_of["arrived"]
    toggle.call(false)
    assert_equal [ "absent" ], matrix["participants"].first["checkboxes"]
    assert_not day_of["personnes"].first["arrived"]
  end

  test "le Jour J : la séance du jour, sinon la prochaine, sinon la dernière ; ?seance= en choisit une autre" do
    past = seance!(@session, Date.current - 10, lieu: "Verger d'Exemple")
    following = seance!(@session, Date.current + 3)
    assert_equal following.id, day_of.dig("seance", "id"), "pas de séance aujourd'hui : la prochaine"
    assert_equal past.id, day_of(@selected_list.id, seance: past.id).dig("seance", "id")
    assert_equal "Verger d'Exemple", day_of(@selected_list.id, seance: past.id).dig("seance", "lieu")
    assert_equal following.id, day_of(@selected_list.id, seance: 0).dig("seance", "id"), "une séance d'ailleurs ne se choisit pas"

    today = seance!(@session, Date.current)
    assert_equal today.id, day_of.dig("seance", "id")
    assert_equal 3, day_of["class_sessions"].size

    other = session!("Sans séance")
    j = day_of(other.training_root.id)
    assert_nil j["seance"]
    assert_equal [], j["class_sessions"]
  end

  test "le Jour J : les inscrit·es qui ont une place, par nom, avec leurs remarques ; le groupe et les formateur·rices" do
    seance!(@session, Date.current)
    register!("Zoé", "confirmed", remarks: "Végétarienne")
    register!("Bruno", "registered")
    register!("Carla", "waitlist")
    register!("Dora", "cancelled")
    trainer = @hub.contacts.create!(kind: "person", first_name: "Fanny", last_name: "Exemple", email: "fanny@exemple.org", phone: "+32 470 00 00 00")
    @session.update!(facilitator_ids: [ trainer.id ])

    j = day_of
    assert_equal [ "Bruno EXEMPLE", "Zoé EXEMPLE" ], j["personnes"].map { |p| p["nom"] }
    assert_equal [ nil, "Végétarienne" ], j["personnes"].map { |p| p["remarks"] }
    assert_equal [ "bruno@exemple.org", "zoé@exemple.org" ].sort, j["write_to_group"].sort
    assert_equal [ { "id" => trainer.id, "nom" => trainer.display_name, "telephone" => "+32 470 00 00 00", "email" => "fanny@exemple.org" } ], j["formateurs"]
    assert_equal 0, j["arrived"]
  end

  test "sans le grant academio : les présences s'ouvrent quand même (la garde est celle de l'outil Formation)" do
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    seance!(@session, Date.current)
    register!("Alice", "confirmed")
    assert_equal 1, matrix["participants"].size
    assert_equal 1, day_of["personnes"].size
  end

  test "une session fermée dont je ne suis pas membre : 404, rien ne sort" do
    closed = session!("Session fermée", membre: @other_one)
    register!("Secret", "confirmed", liste: closed.training_root)
    memberships(:one_wallonie).update_column(:role, "member")
    %w[attendance day-of].each do |page|
      get "/api/v1/my/academy/sessions/#{closed.training_root.id}/#{page}"
      assert_response :not_found
      assert_not_includes response.body, "Secret"
    end
  end

  test "isolation : la liste d'un autre hub et un outil Participants hors Academy sortent en 404" do
    Membership.find_or_create_by!(user: @me, hub: hubs(:catalunya)) { |m| m.role = "admin" }
    elsewhere = Current.set(user: @me, hub: hubs(:catalunya)) { session!("Poda catalana", hub: hubs(:catalunya)) }
    circle = session!("Cercle", kind: "circle")
    [ elsewhere.training_root.id, circle.tools.find_by(kind: "participant_list").root_recording.id ].each do |id|
      %w[attendance day-of].each do |page|
        get "/api/v1/my/academy/sessions/#{id}/#{page}"
        assert_response :not_found
      end
    end
  end

  test "un jeton sans le scope projecto : 403" do
    delete session_path
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[academio])
    get "/api/v1/my/academy/sessions/#{@selected_list.id}/day-of", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "le drapeau lecture suit la garde d'écriture du projet, comme l'écran v1" do
    page = ::Academio::AttendancePage.new(@selected_list, scope: Recording.visible_to(@me, @hub))
    assert JSON.parse(AcademyAttendancesResource.new(page, params: { lecture: true }).serialize).dig("academy_presences", "session", "lecture")
    assert_equal false, matrix.dig("session", "lecture"), "membre du projet : la bascule est offerte"
  end
end
