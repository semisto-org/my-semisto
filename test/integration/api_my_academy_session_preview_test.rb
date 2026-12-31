require "test_helper"

# v2 : l'onglet « Aperçu » d'une session Academy
# (`GET /api/v1/my/academy/sessions/:id/overview`), pour l'écran React
# `/app/academy/sessions/:id/overview`. Les lectures de l'écran v1
# `/participant_lists/:id/overview`, la même garde que l'onglet « Inscrit·es »
# (l'outil Formation : membre du projet, sans grant `academio`), et les
# écritures de la fiche par les portes existantes.
class ApiMyAcademySessionPreviewTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444")
    @venue = @hub.training_locations.create!(name: "Les 4 Sources")
    @session = session!("Taille d'hiver")
    @selected_list = @session.training_root
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def session!(name, hub: @hub, member: @me)
    project = Project.create!(hub: hub, name: name, kind: "academy", academy_status: "planned", registration_mode: "closed",
                             creator: @me, access: "invite_only", max_participants: 12,
                             training_type: (hub == @hub ? @type : nil))
    project.project_memberships.create!(user: member)
    project.install_tool!(kind: "participant_list", name: "Formation", creator: @me) if project.tools.find_by(kind: "participant_list").nil?
    project
  end

  def calendar = @calendar ||= @session.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording

  def class_session!(title, start, finish: nil, all_day: false, **attrs)
    Recording.compose!(bucket: @session, creator: @me, parent: calendar,
                       recordable: ScheduleEntry.new(starts_at: start, ends_at: finish, all_day: all_day, **attrs), title: title)
  end

  def read(id = @selected_list.id, headers: {})
    get "/api/v1/my/academy/sessions/#{id}/overview", headers: headers
    assert_response :success
    JSON.parse(response.body).fetch("academy_session_preview")
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "l'en-tête : l'onglet Aperçu est en v2, et actif ici" do
    a = read
    assert_equal [ @selected_list.id, @session.id, false ], a.values_at("id", "project_id", "reading")
    assert_equal "Taille d'hiver", a.dig("header", "session", "name")
    preview = a.dig("header", "tabs").find { |o| o["key"] == "overview" }
    assert_equal [ "Aperçu", "/app/academy/sessions/#{@selected_list.id}/overview" ], preview.values_at("label", "url")
    assert_equal "/app/academy/sessions/#{@selected_list.id}/settings", a.dig("header", "settings")
    assert_equal "/app/academy/sessions/#{@selected_list.id}/emails", a.dig("emails_auto", "url"), "the e-mails tab is in v2"
  end

  test "les séances : annulées comprises, par date, lieu, rendez-vous, logistique, journée entière" do
    late = class_session!("Jour 2", 3.days.from_now.change(hour: 9), finish: 3.days.from_now.change(hour: 17), location: "Verger du haut")
    early = class_session!("Jour 1", 2.days.from_now.beginning_of_day, all_day: true, meeting_point: "8h30 au parking")
    cancelled = class_session!("Jour 0", 1.day.from_now.change(hour: 9), meeting_point: "Gare")
    cancelled.recordable.update_columns(cancelled_at: Time.current)

    s = read["class_sessions"]
    assert_equal [ cancelled.id, early.id, late.id ], s.map { |x| x["id"] }
    assert_equal [ true, false ], [ s[0]["canceled"], s[0]["logistics"] ], "une séance annulée ne porte pas le badge Logistique (v1)"
    assert_equal [ "Jour 1", "8h30 au parking", true, true ], s[1].values_at("title", "meeting_point", "logistics", "all_day")
    assert_equal [ "Verger du haut", false, false ], s[2].values_at("location", "logistics", "all_day")
    assert_equal "/app/academy/sessions/#{@selected_list.id}/classes/#{late.id}", s[2]["url"]
    assert_equal late.recordable.starts_at.iso8601, s[2]["start"]
    assert_equal late.recordable.ends_at.iso8601, s[2]["finish"]
    assert_nil s[1]["finish"]
    assert_equal "/app/academy/sessions/#{@selected_list.id}/classes/new", read["add_class_session"]
  end

  test "sans Calendrier : pas de séance, ni « Ajouter une séance »" do
    a = read
    assert_empty a["class_sessions"]
    assert_nil a["add_class_session"]
  end

  test "la note et la fiche, avec les listes de choix de la v1" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Fanny", last_name: "Exemple", email: "fanny@exemple.org")
    @session.update!(coordinator_note: "Prévoir les sécateurs", starts_on: Date.new(2027, 3, 15), ends_on: Date.new(2027, 3, 17),
                     training_location: @venue, facilitator_ids: [ contact.id ], registration_mode: "open")
    a = read
    assert_equal "Prévoir les sécateurs", a["note"]
    f = a["record_sheet"]
    assert_equal [ "Taille d'hiver", "2027-03-15", "2027-03-17", 12 ], f.values_at("name", "from", "until", "places")
    assert_equal({ "id" => @type.id, "name" => "Taille", "color" => "#EF4444" }, f["type"])
    assert_equal({ "id" => @venue.id, "name" => "Les 4 Sources" }, f["location"])
    assert_equal [ "open", "Ouverte" ], f.values_at("mode", "mode_label")
    assert_equal "planned", f["status"]
    assert_equal [ { "id" => contact.id, "name" => contact.display_name } ], f["trainers"]
    fo = a["form"]
    assert_includes fo["types"], { "id" => @type.id, "name" => "Taille" }
    assert_includes fo["locations"], { "id" => @venue.id, "name" => "Les 4 Sources" }
    assert_equal Project::ACADEMY_STATUSES, fo["statuses"].map { |x| x["key"] }
    assert_equal Project::REGISTRATION_MODES, fo["modes"].map { |x| x["key"] }
    assert_includes fo["offerable_trainers"], { "id" => contact.id, "name" => contact.display_name }
  end

  # ── Ce qu'il reste à faire pour cette étape ─────────────────────────────

  def kinds(a = read) = a["remaining"].map { |r| r["kind"] }

  def rate!(cents: 10_000)
    @rate ||= Recording.compose!(bucket: @session, creator: @me, parent: @selected_list, title: "Plein tarif",
                                  recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: cents, deposit_cents: 3_000))
  end

  def register!(first_name, paye: 0, status: "registered", created: Time.current)
    contact = @hub.contacts.create!(first_name: first_name, last_name: "Exemple", email: "#{first_name.downcase}@exemple.org")
    rec = Recording.compose!(bucket: @session, creator: @me, parent: @selected_list, title: first_name,
                             recordable: Participant.new(contact: contact, participant_category: rate!.recordable, status: status))
    rec.recordable.update_columns(created_at: created)
    rec.recordable.payments.create!(amount_cents: paye, status: "paid", kind: "deposit", paid_at: Time.current) if paye.positive?
    rec
  end

  test "en préparation : prix, lieu, séance et ouverture manquent, puis chaque ligne s'en va une fois faite" do
    a = read
    assert_equal %w[price place seance opening], kinds(a)
    assert_equal "/app/academy/sessions/#{@selected_list.id}/pricing", a["remaining"].first["url"]
    assert_nil a["price"]

    rate!
    @session.update!(training_location: @venue)
    class_session!("Module 1", 3.months.from_now)
    a = read
    assert_equal %w[opening], kinds(a)
    assert_equal({ "cents" => 10_000, "deposit_cents" => 3_000 }, a["price"])
  end

  test "inscriptions ouvertes : confirmer qui a payé, traiter les vieilles inscriptions, écrire le programme proche" do
    rate!
    @session.update!(training_location: @venue, registration_mode: "open", academy_status: "confirmed")
    class_session!("Module 1", 10.days.from_now.change(hour: 9))
    register!("Alix", paye: 3_000)
    register!("Basile", created: 40.days.ago)
    register!("Clara", paye: 10_000, status: "confirmed")

    a = read
    assert_equal %w[confirm_registrations stale_registrations program], kinds(a)
    confirm, process, program = a["remaining"]
    assert_equal [ 1, false, "/app/academy/sessions/#{@selected_list.id}?filter=confirm" ], confirm.values_at("count", "late", "url")
    assert_equal [ 1, true, "/app/academy/sessions/#{@selected_list.id}?filter=process" ], process.values_at("count", "late", "url")
    assert_equal "Module 1", program["title"]
    assert_equal({ "taken" => 2, "capacity" => 12, "free" => 10 }, a["seats"])
    assert_equal({ "paid_cents" => 13_000, "expected_cents" => 30_000 }, a["money"])

    @session.session_program_items.create!(day: 10.days.from_now.to_date, title: "Accueil")
    assert_not_includes kinds, "program"
  end

  test "la session commencée : l'argent en retard et les présences à encoder" do
    @session.update!(starts_on: 5.days.ago, ends_on: 20.days.from_now, academy_status: "confirmed", training_location: @venue)
    past = class_session!("Module 1", 5.days.ago.change(hour: 9))
    alix = register!("Alix", paye: 3_000, status: "confirmed")

    delay, attendances = read["remaining"]
    assert_equal [ "late_payments", 1, 7_000, true ], delay.values_at("kind", "count", "cents", "late")
    assert_equal [ "attendance", 1, "Module 1" ], attendances.values_at("kind", "count", "title")

    Attendance.create!(schedule_entry: past.recordable, participant: alix.recordable, present: true)
    assert_not_includes kinds, "attendance"
  end

  test "les tâches proches de l'échéance, avec leurs responsables ; les autres sont comptées" do
    todoset = @session.tools.find_by(kind: "todoset")&.root_recording || @session.install_tool!(kind: "todoset", name: "Tâches", creator: @me).root_recording
    list = Recording.compose!(bucket: @session, creator: @me, parent: todoset, recordable: Todolist.new, title: "Logistique")
    near = Recording.compose!(bucket: @session, creator: @me, parent: list, title: "Réserver la salle", recordable: Todo.new(due_on: 2.days.ago.to_date))
    near.recordable.todo_assignments.create!(user: @me)
    Recording.compose!(bucket: @session, creator: @me, parent: list, title: "Un jour", recordable: Todo.new)

    a = read
    task = a["remaining"].find { |r| r["kind"] == "task" }
    assert_equal [ "Réserver la salle", true, [ @me.display_name ] ], task.values_at("title", "late", "people")
    assert task["url"].start_with?("/app/")
    assert_equal 1, a["other_tasks"]
  end

  test "une session annulée ne laisse que les remboursements" do
    register!("Alix", paye: 3_000)
    @session.update!(academy_status: "cancelled")
    assert_equal %w[refunds], kinds
  end

  test "en lecture seule : ni listes de choix, ni « Ajouter une séance », ni Réglages ; une séance s'ouvre en v1" do
    s = class_session!("Jour 1", 2.days.from_now.change(hour: 9))
    page = Api::V1::MyAcademySessionsController::Preview.new(@selected_list, @session, Academio::SessionHeader.new(@selected_list), [ s ], calendar, true)
    a = JSON.parse(AcademySessionPreviewResource.new(page).serialize).fetch("academy_session_preview")
    assert a["reading"]
    assert_nil a["form"]
    assert_nil a["add_class_session"]
    assert_nil a.dig("header", "settings")
    assert_equal "/app/events/#{s.id}", a.dig("class_sessions", 0, "url")
  end

  test "la fiche s'écrit par les portes existantes : la note, le statut, puis le nom et les dates" do
    patch "/api/v1/projects/#{@session.id}/training", params: { coordinator_note: "Une ligne", academy_status: "confirmed" }, headers: ORIGIN, as: :json
    assert_response :success
    patch "/api/v1/projects/#{@session.id}", params: { name: "Taille de printemps", starts_on: "2027-04-01", ends_on: "2027-04-02" }, headers: ORIGIN, as: :json
    assert_response :success
    a = read
    assert_equal "Une ligne", a["note"]
    assert_equal [ "Taille de printemps", "2027-04-01", "2027-04-02", "confirmed" ], a["record_sheet"].values_at("name", "from", "until", "status")
  end

  test "sans le grant academio : l'onglet s'ouvre (la garde est celle de l'outil Formation)" do
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    assert_equal "Taille d'hiver", read.dig("record_sheet", "name")
  end

  test "une session fermée dont je ne suis pas membre : 404, rien ne sort" do
    closed = session!("Session secrète", member: @other_one)
    closed.update!(coordinator_note: "Note secrète")
    memberships(:one_wallonie).update_column(:role, "member")
    get "/api/v1/my/academy/sessions/#{closed.training_root.id}/overview"
    assert_response :not_found
    assert_not_includes response.body, "secrète"
  end

  test "isolation : la session d'un autre hub sort en 404" do
    Membership.find_or_create_by!(user: @me, hub: hubs(:catalunya)) { |m| m.role = "admin" }
    elsewhere = Current.set(user: @me, hub: hubs(:catalunya)) { session!("Poda catalana", hub: hubs(:catalunya)) }
    get "/api/v1/my/academy/sessions/#{elsewhere.training_root.id}/overview"
    assert_response :not_found
  end

  test "un jeton sans le scope projecto : 403" do
    delete session_path
    get "/api/v1/my/academy/sessions/#{@selected_list.id}/overview", headers: auth_for(@me, %w[academio])
    assert_response :forbidden
    assert_equal "Taille d'hiver", read(headers: auth_for(@me, %w[projecto])).dig("record_sheet", "name")
  end
end
