require "test_helper"

# T10 Réunions (ISC-834/822) — LA PAGE DU TYPE, par l'API.
#
# Ce que ce banc prouve : le miroir exact de l'écran (mêmes comptes, même
# registre — un `MeetingTypeLedger` pour les deux) et la MÊME borne d'accès : les
# éditions servies sont celles que le PORTEUR DU JETON peut voir, jamais celles
# qui existent. Un type d'un AUTRE hub est un 404 — l'isolation ne se négocie
# pas par en-tête.
class ApiMeetingTypesTest < ActionDispatch::IntegrationTest
  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day", description: "un par trimestre")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @first_one,
                               access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording
    @auth_one = { "Authorization" => "Bearer #{ApiToken.create!(user: @first_one, hub: @hub, name: "cli-un").raw_token}" }
    @auth_two = { "Authorization" => "Bearer #{ApiToken.create!(user: @second_one, hub: @hub, name: "cli-deux").raw_token}" }
  end

  def edit!(title, at_time, projet: @project, calendrier: @schedule)
    recording = Recording.compose!(bucket: projet, creator: @first_one, parent: calendrier,
                                   recordable: ScheduleEntry.new(starts_at: at_time, meeting_type: @type),
                                   title: title)
    recording.recordable
  end

  test "GET /meeting_types liste les types du hub" do
    get "/api/v1/meeting_types", headers: @auth_one
    assert_response :success
    types = JSON.parse(response.body)["meeting_types"]
    assert_equal [ "Semisto Day" ], types.map { |t| t["name"] }
    assert_equal "un par trimestre", types.first["description"]
  end

  test "GET /meeting_types/:id sert les éditions, leur taux de complétion et le registre des décisions" do
    june = edit!("Semisto Day — été", 60.days.ago)
    september = edit!("Semisto Day — automne", 10.days.ago)
    june.meeting_actions.create!(body: "Recompter la caisse", created_by: @first_one).settle!
    june.meeting_actions.create!(body: "Signer le devis", created_by: @first_one)
    june.update!(minutes: "<h2>Décisions</h2><ul><li>Un second devis avant signature.</li></ul>")

    get "/api/v1/meeting_types/#{@type.id}", headers: @auth_one
    assert_response :success
    payload = JSON.parse(response.body)["meeting_type"]

    assert_equal 2, payload["total_actions"]
    assert_equal 1, payload["settled_actions"]
    assert_equal [ september.id, june.id ], payload["editions"].map { |e| e["schedule_entry_id"] },
      "la plus récente d'abord, comme à l'écran"

    edition_june = payload["editions"].find { |e| e["schedule_entry_id"] == june.id }
    assert_equal 2, edition_june["actions_total"]
    assert_equal 1, edition_june["actions_settled"]
    assert_equal 1, edition_june["actions_outstanding"]
    assert_equal 50, edition_june["completion_percent"]

    assert_equal 1, payload["decisions"].size
    assert_equal "Un second devis avant signature.", payload["decisions"].first["decision"]
    assert_equal june.recording.id, payload["decisions"].first["recording_id"]
  end

  test "les éditions d'un projet fermé ne fuient pas par l'API" do
    open = edit!("Semisto Day — ouvert", 20.days.ago)
    closed = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @first_one, access: "invite_only")
    calendar = closed.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording
    edit!("Semisto Day — fermé", 10.days.ago, projet: closed, calendrier: calendar)

    get "/api/v1/meeting_types/#{@type.id}", headers: @auth_two
    assert_response :success
    editions = JSON.parse(response.body)["meeting_type"]["editions"]
    assert_equal [ open.id ], editions.map { |e| e["schedule_entry_id"] },
      "l'API ne donne jamais plus que l'UI au même utilisateur"
  end

  test "un type d'un autre hub est introuvable" do
    other_hub = Hub.create!(name: "Bruxelles", slug: "bxl-t10")
    foreign = other_hub.meeting_types.create!(name: "Comité")

    get "/api/v1/meeting_types/#{foreign.id}", headers: @auth_one
    assert_response :not_found
  end

  test "PATCH /meeting_types/:id allume l'appel à sujets (admins du hub seulement)" do
    get "/api/v1/meeting_types", headers: @auth_one
    assert_equal false, JSON.parse(response.body)["meeting_types"].first["topics_call_enabled"], "éteint par défaut"

    patch "/api/v1/meeting_types/#{@type.id}", params: { topics_call_enabled: true }, headers: @auth_one, as: :json
    assert_response :success
    assert_equal true, JSON.parse(response.body).dig("meeting_type", "topics_call_enabled")
    assert @type.reload.topics_call_enabled

    patch "/api/v1/meeting_types/#{@type.id}", params: { topics_call_enabled: false }, headers: @auth_two, as: :json
    assert_response :forbidden
    assert @type.reload.topics_call_enabled

    patch "/api/v1/meeting_types/#{@type.id}", params: { organizer_reminder_enabled: true }, headers: @auth_one, as: :json
    assert_response :success
    assert @type.reload.organizer_reminder_enabled
    assert @type.topics_call_enabled, "un réglage absent de la requête ne bouge pas"

    patch "/api/v1/meeting_types/#{@type.id}", params: {}, headers: @auth_one, as: :json
    assert_response :bad_request
  end
end
