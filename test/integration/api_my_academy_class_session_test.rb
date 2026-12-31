require "test_helper"

# v2 : ajouter ou modifier une séance d'une session Academy
# (`GET /api/v1/my/academy/sessions/:id/classes/new` et `…/seances/:class_session_id`),
# pour l'écran React `/app/academy/sessions/:id/classes/…`. La garde est celle
# de l'onglet « Aperçu » ; les écritures passent par les portes existantes du
# composer (`/recordings/:id/schedule_entries`, `/recordings/:id/schedule_entry`)
# et de l'annulation (`/recordings/:id/cancel`).
class ApiMyAcademyClassSessionTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    @session = session!("Taille d'hiver")
    @selected_list = @session.training_root
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def session!(name, hub: @hub, member: @me)
    project = Project.create!(hub: hub, name: name, kind: "academy", academy_status: "planned", registration_mode: "closed",
                             creator: @me, access: "invite_only", max_participants: 12)
    project.project_memberships.create!(user: member)
    project.install_tool!(kind: "participant_list", name: "Formation", creator: @me) if project.tools.find_by(kind: "participant_list").nil?
    project
  end

  def calendar(project = @session) = project.tools.find_by(kind: "schedule")&.root_recording ||
                                      project.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording

  def class_session!(title, start, project: @session, **attrs)
    Recording.compose!(bucket: project, creator: @me, parent: calendar(project),
                       recordable: ScheduleEntry.new(starts_at: start, ends_at: start + 2.hours, **attrs), title: title)
  end

  def read(path, headers: {})
    get "/api/v1/my/academy/sessions/#{@selected_list.id}/classes/#{path}", headers: headers
    assert_response :success
    JSON.parse(response.body).fetch("academy_class_session")
  end

  test "une nouvelle séance : les défauts du composer v1, une heure plus tard pour une heure" do
    cal = calendar
    travel_to Time.zone.local(2027, 3, 15, 10, 20) do
      s = read("new")
      assert_nil s["id"]
      assert_equal [ @selected_list.id, @session.id, cal.id, false ], s.values_at("session_id", "project_id", "calendar_id", "reading")
      assert_equal [ "", "2027-03-15", "11:00", "2027-03-15", "12:00", false ],
                   s["fields"].values_at("title", "start_date", "start_time", "end_date", "end_time", "all_day")
      assert_equal [ "", "", "", "", [] ], s["fields"].values_at("meeting_point", "accommodation", "meal", "to_take", "facilitators")
      assert_equal [ "", true ], s["fields"].values_at("unrolled", "unrolled_editable")
      assert_nil s["cancellation"]
      assert_equal "/app/academy/sessions/#{@selected_list.id}/overview", s["return_to"]
      assert_equal "/app/events/new?target_project_id=#{@session.id}", s.dig("links", "more_options")
      assert_not s["links"].key?("ancienne"), "plus de détour par la page v1"
      assert_equal "Taille d'hiver", s.dig("header", "session", "name")
    end
  end

  test "sans Calendrier : rien à ajouter, 404" do
    get "/api/v1/my/academy/sessions/#{@selected_list.id}/classes/new"
    assert_response :not_found
  end

  test "une séance : ses champs, sa logistique et ses animateurs" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Fanny", last_name: "Exemple", email: "fanny@exemple.org")
    rec = class_session!("Jour 1", Time.zone.local(2027, 3, 15, 9, 0), meeting_point: "8h30 au parking",
                                                               packing_list: "Sécateur\nGants", facilitator_ids: [ contact.id ])
    rec.recordable.update!(accommodation_info: "<p>Gîte <strong>sur place</strong></p>")
    s = read(rec.id)
    assert_equal rec.id, s["id"]
    assert_equal [ "Jour 1", "2027-03-15", "09:00", "2027-03-15", "11:00", false ],
                 s["fields"].values_at("title", "start_date", "start_time", "end_date", "end_time", "all_day")
    assert_equal [ "8h30 au parking", "Sécateur\nGants", [ contact.id ] ], s["fields"].values_at("meeting_point", "to_take", "facilitators")
    assert_includes s.dig("fields", "accommodation"), "<strong>sur place</strong>"
    assert_includes s["offerable_facilitators"], { "id" => contact.id, "name" => contact.display_name }
    assert_equal({ "canceled" => false, "reason" => nil, "possible" => true, "restore" => false }, s["cancellation"])
    assert_equal [ false, false ], s.values_at("series", "rule")
    assert_equal [ "/app/events/#{rec.id}/edit", "/app/events/#{rec.id}" ], s["links"].values_at("more_options", "record_sheet")
    assert_not s["links"].key?("ancienne"), "plus de détour par la page v1"
    assert_equal [ true, true ], s["fields"].values_at("accommodation_editable", "meal_editable")
  end

  test "un hébergement et des repas avec une vidéo ou un cadre intégré s'éditent : bloc gardé intact, balise brute du client retirée" do
    video = %(<video src="https://exemple.org/v.mp4"></video>)
    frame = %(<iframe src="https://exemple.org/carte"></iframe>)
    rec = class_session!("Jour 1", Time.zone.local(2027, 3, 15, 9, 0))
    rec.recordable.update!(accommodation_info: "<p>Gîte</p>", meals_info: "<p>Buffet</p>")
    ActionText::RichText.where(record: rec.recordable, name: "accommodation_info").update_all(body: %(<p>Gîte</p>#{video}))
    ActionText::RichText.where(record: rec.recordable, name: "meals_info").update_all(body: %(<p>Buffet</p>#{frame}))

    fields = read(rec.id)["fields"]
    assert_equal [ true, true ], fields.values_at("accommodation_editable", "meal_editable")
    assert_includes fields["accommodation"], "<bloc-garde"
    assert_not_includes fields["accommodation"], "<video"
    assert_includes fields["meal"], %(genre="cadre")
    assert_not_includes fields["meal"], "<iframe"

    patch "/api/v1/recordings/#{rec.id}/schedule_entry", headers: ORIGIN, as: :json,
          params: { schedule_entry: { accommodation_info: fields["accommodation"].sub("Gîte", "Gîte revu"), meals_info: %(<p>Neuf</p>#{frame}#{frame}<iframe src="https://exemple.org/etranger"></iframe>) } }
    assert_response :success
    entry = rec.recordable.reload
    assert_includes entry.accommodation_info.body.to_html, "Gîte revu"
    assert_includes entry.accommodation_info.body.to_html, video, "la vidéo stockée revient telle quelle"
    assert_equal 1, entry.meals_info.body.to_html.scan(frame).size, "le cadre stocké reste, une seule fois"
    assert_not_includes entry.meals_info.body.to_html, "etranger", "un cadre brut venu d'ailleurs n'est jamais écrit"
    assert_includes entry.meals_info.body.to_html, "Neuf"
  end

  # Portée « toutes » : l'écran a chargé l'OCCURRENCE, la série est ce qu'on réécrit. Le texte
  # servi (et ses blocs) est celui de l'occurrence ; on résout contre l'inventaire réuni des deux.
  test "série, portée « toutes » : le bloc gardé de l'occurrence affichée et celui de la série reviennent, sans doublon ni bloc étranger" do
    video = %(<video src="https://exemple.org/v.mp4"></video>)
    frame = %(<iframe src="https://exemple.org/carte"></iframe>)
    foreign = %(<iframe src="https://exemple.org/etranger"></iframe>)
    series = class_session!("Chaque lundi", Time.zone.local(2027, 3, 15, 9, 0), recurrence: "weekly", recurrence_role: "series")
    occ = class_session!("Lundi 22", Time.zone.local(2027, 3, 22, 9, 0), recurrence_role: "instance", series_id: series.recordable.id)
    [ series, occ ].each { |r| r.recordable.update!(accommodation_info: "<p>Gîte</p>") }
    ActionText::RichText.where(record: series.recordable, name: "accommodation_info").update_all(body: %(<p>Gîte série</p>#{frame}))
    ActionText::RichText.where(record: occ.recordable, name: "accommodation_info").update_all(body: %(<p>Gîte lundi</p>#{video}))

    fields = read(occ.id)["fields"]
    assert_includes fields["accommodation"], %(genre="video"), "l'écran sert le texte de l'occurrence"
    assert_not_includes fields["accommodation"], %(genre="cadre")

    patch "/api/v1/recordings/#{occ.id}/schedule_entry", headers: ORIGIN, as: :json,
          params: { recurring_scope: "all", schedule_entry: { accommodation_info: fields["accommodation"].sub("Gîte lundi", "Gîte revu") + fields["accommodation"].scan(/<bloc-garde[^>]*><\/bloc-garde>/).first + foreign } }
    assert_response :success
    text = series.recordable.reload.accommodation_info.body.to_html
    assert_includes text, "Gîte revu"
    assert_equal 1, text.scan(video).size, "le bloc de l'occurrence affichée est gardé, une seule fois"
    assert_not_includes text, "etranger", "un bloc brut venu d'ailleurs est retiré"
  end

  test "série, portée « toutes » : le 422 de non-relisibilité se juge sur le texte servi à l'écran, celui de l'occurrence" do
    series = class_session!("Chaque lundi", Time.zone.local(2027, 3, 15, 9, 0), recurrence: "weekly", recurrence_role: "series")
    occ = class_session!("Lundi 22", Time.zone.local(2027, 3, 22, 9, 0), recurrence_role: "instance", series_id: series.recordable.id)
    [ series, occ ].each { |r| r.recordable.update!(accommodation_info: "<p>Avant</p>") }
    ActionText::RichText.where(record: series.recordable, name: "accommodation_info").update_all(body: %(<p>Série propre</p>))
    ActionText::RichText.where(record: occ.recordable, name: "accommodation_info").update_all(body: %(<p>Avant</p><img src="pomme.png">))
    assert_equal false, read(occ.id).dig("fields", "accommodation_editable")

    patch "/api/v1/recordings/#{occ.id}/schedule_entry", headers: ORIGIN, as: :json,
          params: { recurring_scope: "all", schedule_entry: { accommodation_info: "<p>Écrasé</p>" } }
    assert_response :unprocessable_content
    assert_equal "accommodation_info_not_editable", JSON.parse(response.body).dig("error", "code")
    assert_includes series.recordable.reload.accommodation_info.body.to_html, "Série propre"
  end

  test "un hébergement que l'éditeur ne sait pas relire reste en lecture : 422 accommodation_info_not_editable" do
    rec = class_session!("Jour 1", Time.zone.local(2027, 3, 15, 9, 0))
    rec.recordable.update!(accommodation_info: "<p>Avant</p>")
    ActionText::RichText.where(record: rec.recordable, name: "accommodation_info").update_all(body: %(<p>Avant</p><img src="pomme.png">))
    assert_equal false, read(rec.id).dig("fields", "accommodation_editable")

    patch "/api/v1/recordings/#{rec.id}/schedule_entry", headers: ORIGIN, as: :json, params: { schedule_entry: { accommodation_info: "<p>Écrasé</p>" } }
    assert_response :unprocessable_content
    assert_equal "accommodation_info_not_editable", JSON.parse(response.body).dig("error", "code")
    assert_includes rec.recordable.reload.accommodation_info.body.to_html, "pomme.png"
  end

  test "la règle d'une série ne s'annule pas ; la portée s'offre" do
    rec = class_session!("Chaque lundi", Time.zone.local(2027, 3, 15, 9, 0), recurrence: "weekly", recurrence_role: "series")
    s = read(rec.id)
    assert_equal [ true, true ], s.values_at("series", "rule")
    assert_equal false, s.dig("cancellation", "possible")
  end

  test "une séance d'une autre session, à la corbeille, ou d'un autre hub : 404" do
    elsewhere = session!("Greffe")
    other = class_session!("Ailleurs", 2.days.from_now, project: elsewhere)
    get "/api/v1/my/academy/sessions/#{@selected_list.id}/classes/#{other.id}"
    assert_response :not_found

    discarded = class_session!("Jetée", 2.days.from_now)
    discarded.trash!
    get "/api/v1/my/academy/sessions/#{@selected_list.id}/classes/#{discarded.id}"
    assert_response :not_found

    Membership.find_or_create_by!(user: @me, hub: hubs(:catalunya)) { |m| m.role = "admin" }
    far = Current.set(user: @me, hub: hubs(:catalunya)) { session!("Poda", hub: hubs(:catalunya)) }
    get "/api/v1/my/academy/sessions/#{far.training_root.id}/classes/new"
    assert_response :not_found
  end

  test "une session fermée dont je ne suis pas membre : 404, rien ne sort" do
    closed = session!("Session secrète", member: @other_one)
    rec = class_session!("Séance secrète", 2.days.from_now, project: closed)
    memberships(:one_wallonie).update_column(:role, "member")
    get "/api/v1/my/academy/sessions/#{closed.training_root.id}/classes/#{rec.id}"
    assert_response :not_found
    assert_not_includes response.body, "secrète"
  end

  test "un jeton sans le scope projecto : 403" do
    calendar
    delete session_path
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[academio])
    get "/api/v1/my/academy/sessions/#{@selected_list.id}/classes/new", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  test "l'aller-retour par les portes du composer : ajouter, modifier, annuler, rétablir, supprimer" do
    cal = calendar
    post "/api/v1/recordings/#{cal.id}/schedule_entries", headers: ORIGIN, as: :json,
                                                          params: { schedule_entry: { title: "Jour 1", starts_at: "2027-03-15T09:00", ends_at: "2027-03-15T17:00",
                                                                                      all_day: false, meeting_point: "Gare", packing_list: "Bottes\nGants" } }
    assert_response :created
    id = JSON.parse(response.body).fetch("recording").fetch("id")
    s = read(id)
    assert_equal [ "Jour 1", "2027-03-15", "09:00", "17:00", "Gare", "Bottes\nGants" ],
                 s["fields"].values_at("title", "start_date", "start_time", "end_time", "meeting_point", "to_take")

    patch "/api/v1/recordings/#{id}/schedule_entry", headers: ORIGIN, as: :json,
                                                     params: { schedule_entry: { title: "Jour un", starts_at: "2027-03-16T00:00", ends_at: "", all_day: true } }
    assert_response :success
    assert_equal [ "Jour un", "2027-03-16", true, "Gare" ], read(id)["fields"].values_at("title", "start_date", "all_day", "meeting_point")

    post "/api/v1/recordings/#{id}/cancel", params: { reason: "Météo" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal({ "canceled" => true, "reason" => "Météo", "possible" => false, "restore" => true }, read(id)["cancellation"])
    delete "/api/v1/recordings/#{id}/cancel", headers: ORIGIN
    assert_response :success
    assert_equal false, read(id).dig("cancellation", "canceled")

    delete "/api/v1/recordings/#{id}/schedule_entry", headers: ORIGIN
    assert_response :no_content
    get "/api/v1/my/academy/sessions/#{@selected_list.id}/classes/#{id}"
    assert_response :not_found
  end
end
