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
    @un = users(:one)
    @deux = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day", description: "un par trimestre")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @un,
                               access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @un).root_recording
    @auth_un = { "Authorization" => "Bearer #{ApiToken.create!(user: @un, hub: @hub, name: "cli-un").raw_token}" }
    @auth_deux = { "Authorization" => "Bearer #{ApiToken.create!(user: @deux, hub: @hub, name: "cli-deux").raw_token}" }
  end

  def editer!(titre, quand, projet: @project, calendrier: @schedule)
    recording = Recording.compose!(bucket: projet, creator: @un, parent: calendrier,
                                   recordable: ScheduleEntry.new(starts_at: quand, meeting_type: @type),
                                   title: titre)
    recording.recordable
  end

  test "GET /meeting_types liste les types du hub" do
    get "/api/v1/meeting_types", headers: @auth_un
    assert_response :success
    types = JSON.parse(response.body)["meeting_types"]
    assert_equal [ "Semisto Day" ], types.map { |t| t["name"] }
    assert_equal "un par trimestre", types.first["description"]
  end

  test "GET /meeting_types/:id sert les éditions, leur taux de complétion et le registre des décisions" do
    juin = editer!("Semisto Day — été", 60.days.ago)
    septembre = editer!("Semisto Day — automne", 10.days.ago)
    juin.meeting_actions.create!(body: "Recompter la caisse", created_by: @un).settle!
    juin.meeting_actions.create!(body: "Signer le devis", created_by: @un)
    juin.update!(minutes: "<h2>Décisions</h2><ul><li>Un second devis avant signature.</li></ul>")

    get "/api/v1/meeting_types/#{@type.id}", headers: @auth_un
    assert_response :success
    payload = JSON.parse(response.body)["meeting_type"]

    assert_equal 2, payload["total_actions"]
    assert_equal 1, payload["settled_actions"]
    assert_equal [ septembre.id, juin.id ], payload["editions"].map { |e| e["schedule_entry_id"] },
      "la plus récente d'abord, comme à l'écran"

    edition_juin = payload["editions"].find { |e| e["schedule_entry_id"] == juin.id }
    assert_equal 2, edition_juin["actions_total"]
    assert_equal 1, edition_juin["actions_settled"]
    assert_equal 1, edition_juin["actions_outstanding"]
    assert_equal 50, edition_juin["completion_percent"]

    assert_equal 1, payload["decisions"].size
    assert_equal "Un second devis avant signature.", payload["decisions"].first["decision"]
    assert_equal juin.recording.id, payload["decisions"].first["recording_id"]
  end

  test "les éditions d'un projet fermé ne fuient pas par l'API" do
    ouverte = editer!("Semisto Day — ouvert", 20.days.ago)
    ferme = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @un, access: "invite_only")
    calendrier = ferme.install_tool!(kind: "schedule", name: "Calendrier", creator: @un).root_recording
    editer!("Semisto Day — fermé", 10.days.ago, projet: ferme, calendrier: calendrier)

    get "/api/v1/meeting_types/#{@type.id}", headers: @auth_deux
    assert_response :success
    editions = JSON.parse(response.body)["meeting_type"]["editions"]
    assert_equal [ ouverte.id ], editions.map { |e| e["schedule_entry_id"] },
      "l'API ne donne jamais plus que l'UI au même utilisateur"
  end

  test "un type d'un autre hub est introuvable" do
    autre_hub = Hub.create!(name: "Bruxelles", slug: "bxl-t10")
    etranger = autre_hub.meeting_types.create!(name: "Comité")

    get "/api/v1/meeting_types/#{etranger.id}", headers: @auth_un
    assert_response :not_found
  end

  test "PATCH /meeting_types/:id allume l'appel à sujets (admins du hub seulement)" do
    get "/api/v1/meeting_types", headers: @auth_un
    assert_equal false, JSON.parse(response.body)["meeting_types"].first["topics_call_enabled"], "éteint par défaut"

    patch "/api/v1/meeting_types/#{@type.id}", params: { topics_call_enabled: true }, headers: @auth_un, as: :json
    assert_response :success
    assert_equal true, JSON.parse(response.body).dig("meeting_type", "topics_call_enabled")
    assert @type.reload.topics_call_enabled

    patch "/api/v1/meeting_types/#{@type.id}", params: { topics_call_enabled: false }, headers: @auth_deux, as: :json
    assert_response :forbidden
    assert @type.reload.topics_call_enabled

    patch "/api/v1/meeting_types/#{@type.id}", params: { organizer_reminder_enabled: true }, headers: @auth_un, as: :json
    assert_response :success
    assert @type.reload.organizer_reminder_enabled
    assert @type.topics_call_enabled, "un réglage absent de la requête ne bouge pas"

    patch "/api/v1/meeting_types/#{@type.id}", params: {}, headers: @auth_un, as: :json
    assert_response :bad_request
  end
end
