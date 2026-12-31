require "test_helper"

# ISC-1584 — les PROPOSITIONS par l'API : même modèle, mêmes refus que l'écran,
# chacun sous son code. Un jeton valide ne contourne aucune garde.
class ApiAgendaProposalsTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @lecteur = User.create!(email_address: "lecteur-api-prop@example.com", password: "password", full_name: "Lou Lecteur")
    Membership.create!(user: @lecteur, hub: @hub, role: "member")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @participant, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry = reunion!("Semisto Day — automne", 3.days.from_now)
    @recording = @entry.recording
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @participant.id ])
    @auth_organizer = jeton(@organizer)
    @auth_participant = jeton(@participant)
    @auth_reader = jeton(@lecteur)
  end

  def jeton(u) = { "Authorization" => "Bearer #{ApiToken.create!(user: u, hub: @hub, name: "cli-#{u.id}").raw_token}" }

  def reunion!(title, at_time)
    Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: at_time, ends_at: at_time + 3.hours, meeting_type: @type),
      title: title).recordable
  end

  def base = "/api/v1/recordings/#{@recording.id}/agenda_proposals"
  def json = JSON.parse(response.body)

  test "le participant propose et lit ; l'organisateur valide — le point arrive en fin d'ODJ" do
    post base, headers: @auth_participant, params: { title: "Budget pépinière", description: "Deux devis." }
    assert_response :created
    prop = json["agenda_proposal"]
    assert_equal "Budget pépinière", prop["title"]
    assert_equal @participant.id, prop.dig("author", "id")

    get base, headers: @auth_participant
    assert_response :success
    assert_equal [ "Budget pépinière" ], json["agenda_proposals"].map { |p| p["title"] }
    assert_equal true, json["can_propose"]
    assert_equal false, json["can_decide"]
    assert_nil json["postpone_target"]

    post "#{base}/#{prop["id"]}/accept", headers: @auth_organizer
    assert_response :created
    assert_equal "Budget pépinière", json.dig("agenda_item", "title")
    assert_equal @participant.id, json.dig("agenda_item", "owner_id")
    assert_empty @entry.agenda_proposals.reload
  end

  test "les refus nommés : participants_only, organizers_only, author_or_organizers_only" do
    post base, headers: @auth_reader, params: { title: "Intrusion" }
    assert_response :forbidden
    assert_equal "participants_only", json.dig("error", "code")

    post base, headers: @auth_organizer, params: { title: "Point de l'orga" }
    id = json.dig("agenda_proposal", "id")

    post "#{base}/#{id}/accept", headers: @auth_participant
    assert_response :forbidden
    assert_equal "organizers_only", json.dig("error", "code")

    post "#{base}/#{id}/postpone", headers: @auth_participant
    assert_response :forbidden
    assert_equal "organizers_only", json.dig("error", "code")

    delete "#{base}/#{id}", headers: @auth_participant
    assert_response :forbidden
    assert_equal "author_or_organizers_only", json.dig("error", "code")
  end

  test "reporter : 422 no_next_meeting avec le message, puis réattachement une fois l'édition planifiée" do
    post base, headers: @auth_participant, params: { title: "Budget pépinière" }
    id = json.dig("agenda_proposal", "id")

    post "#{base}/#{id}/postpone", headers: @auth_organizer
    assert_response :unprocessable_content
    assert_equal "no_next_meeting", json.dig("error", "code")
    assert_match "Aucune prochaine réunion « Semisto Day »", json.dig("error", "message")

    target = reunion!("Semisto Day — décembre", 20.days.from_now)
    get base, headers: @auth_organizer
    assert_equal target.recording.id, json.dig("postpone_target", "recording_id")

    post "#{base}/#{id}/postpone", headers: @auth_organizer
    assert_response :success
    assert_equal target.recording.id, json.dig("postponed_to", "recording_id")
    assert_equal @recording.id, json.dig("agenda_proposal", "postponed_from", "recording_id")
  end

  test "annulé : 409 event_cancelled ; hors mode réunion : 422 not_a_meeting" do
    @entry.cancel!(@organizer)
    post base, headers: @auth_participant, params: { title: "Trop tard" }
    assert_response :conflict
    assert_equal "event_cancelled", json.dig("error", "code")

    @entry.reinstate!(@organizer)
    @entry.update!(meeting_mode: false)
    get base, headers: @auth_participant
    assert_response :unprocessable_content
    assert_equal "not_a_meeting", json.dig("error", "code")
  end

  test "l'auteur retire sa proposition (204)" do
    post base, headers: @auth_participant, params: { title: "Oups" }
    delete "#{base}/#{json.dig("agenda_proposal", "id")}", headers: @auth_participant
    assert_response :no_content
    assert_empty @entry.agenda_proposals.reload
  end

  test "l'OpenAPI documente les cinq gestes" do
    get "/api/v1/openapi", headers: @auth_organizer
    paths = JSON.parse(response.body)["paths"]
    assert paths.dig("/recordings/{recording_id}/agenda_proposals", "get")
    assert paths.dig("/recordings/{recording_id}/agenda_proposals", "post")
    assert paths.dig("/recordings/{recording_id}/agenda_proposals/{id}", "delete")
    assert_match "no_next_meeting", paths.dig("/recordings/{recording_id}/agenda_proposals/{id}/postpone", "post", "summary")
    assert paths.dig("/recordings/{recording_id}/agenda_proposals/{id}/accept", "post")
  end

  test "un participant désigné en LECTURE sur le projet propose par l'API (décision 29/09)" do
    guest = User.create!(email_address: "invite-api@example.com", password: "password", full_name: "Iris Invitée")
    Membership.create!(user: guest, hub: @hub, role: "member")
    @entry.designate_participants!([ @participant.id, guest.id ])
    auth = jeton(guest)

    post base, headers: auth, params: { title: "Point d'une invitée" }
    assert_response :created
    delete "#{base}/#{json.dig("agenda_proposal", "id")}", headers: auth
    assert_response :no_content
  end

  test "réunion terminée : 409 proposals_closed au dépôt, et can_propose faux (décision 29/09)" do
    @entry.start_meeting!(@organizer)
    @entry.end_meeting!(@organizer)
    post base, headers: @auth_participant, params: { title: "Trop tard" }
    assert_response :conflict
    assert_equal "proposals_closed", json.dig("error", "code")
    get base, headers: @auth_participant
    assert_equal false, json["can_propose"]
    assert_equal true, json["proposals_closed"]
  end

  # ── Michael, 2026-12-15 — refus motivé et soutiens (« 👍 ») ────────────────

  test "refuser avec une note, la modifier, la supprimer ; soutenir et retirer son soutien" do
    post base, headers: @auth_participant, params: { title: "Budget pépinière" }
    id = json.dig("agenda_proposal", "id")

    post "#{base}/#{id}/refuse", headers: @auth_participant, params: { note: "Non" }
    assert_response :forbidden
    assert_equal "organizers_only", json.dig("error", "code")

    patch "#{base}/#{id}/refusal_note", headers: @auth_organizer, params: { note: "Trop tôt" }
    assert_response :conflict
    assert_equal "not_refused", json.dig("error", "code")

    post "#{base}/#{id}/refuse", headers: @auth_organizer, params: { note: "Déjà tranché en octobre." }
    assert_response :success
    assert_equal "Déjà tranché en octobre.", json.dig("agenda_proposal", "refusal_note")
    assert_equal @organizer.id, json.dig("agenda_proposal", "refused_by", "id")
    assert json.dig("agenda_proposal", "refused_at")
    assert Notification.exists?(recipient: @participant, kind: "agenda_proposal_refused")

    patch "#{base}/#{id}/refusal_note", headers: @auth_organizer, params: { note: "" }
    assert_response :success
    assert_nil json.dig("agenda_proposal", "refusal_note")
    assert json.dig("agenda_proposal", "refused_at")

    post "#{base}/#{id}/support", headers: @auth_participant
    assert_response :forbidden
    assert_equal "supporters_only", json.dig("error", "code")

    post "#{base}/#{id}/support", headers: @auth_organizer
    assert_response :success
    assert_equal [ @organizer.id ], json.dig("agenda_proposal", "supporters").map { |u| u["id"] }

    delete "#{base}/#{id}/support", headers: @auth_organizer
    assert_response :success
    assert_empty json.dig("agenda_proposal", "supporters")
  end
end
