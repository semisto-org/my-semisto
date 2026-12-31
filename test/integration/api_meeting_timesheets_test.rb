require "test_helper"

# #1140 — POINTER LES HEURES DE TOUS LES PARTICIPANTS par l'API :
# `POST /recordings/{id}/timesheets`. Le test central est la GARDE — elle vit au
# modèle, donc un jeton parfaitement valide dont le porteur n'organise pas la
# réunion repart en 403 `not_organizer`. L'API polymorphe ne contourne pas la
# règle de l'écran, elle la traduit.
class ApiMeetingTimesheetsTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @guest = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer,
                               time_tracking_enabled: true)
    [ @organizer, @guest ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    start = 7.days.ago.change(hour: 9, min: 30)
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: start, ends_at: start + 150.minutes),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.update!(meeting_started_at: start, meeting_ended_at: start + 150.minutes)
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @guest.id ])

    @auth_organizer = { "Authorization" => "Bearer #{ApiToken.create!(user: @organizer, hub: @hub, name: 'cli-orga').raw_token}" }
    @auth_invite = { "Authorization" => "Bearer #{ApiToken.create!(user: @guest, hub: @hub, name: 'cli-invite').raw_token}" }
  end

  def lignes = Timesheet.joins(:recording).where(recordings: { bucket_id: @project.id })

  test "POST compose une ligne par personne et rend les recordings créés" do
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
         params: { hours: 2.5, description: "Semisto Day — automne",
                   people: [ { user_id: @organizer.id, kilometers: 0 },
                             { user_id: @guest.id, kilometers: 18, billable: false } ] }
    assert_response :created

    body = JSON.parse(response.body)
    assert_equal 2, body["recordings"].size
    assert_equal [ "Timesheet" ], body["recordings"].map { |r| r["recordable_type"] }.uniq

    row = lignes.find_by(user_id: @guest.id)
    assert_equal 2.5, row.hours.to_f
    assert_equal 18, row.kilometers
    assert_not row.billable?
    assert_equal "Semisto Day — automne", row.description
    assert_equal @entry.group_timesheet_day, row.worked_on
    assert_equal @organizer.id, row.recording.creator_id
  end

  # Michael, 2026-12-17 : un participant pointe SA ligne, rattachée à
  # l'événement, et rien d'autre.
  test "un participant pointe sa propre ligne, rattachée à l'événement" do
    assert_difference -> { lignes.count }, 1 do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
           params: { hours: 2.5, people: [ { user_id: @guest.id, kilometers: 12 } ] }
    end
    assert_response :created
    row = lignes.find_by!(user_id: @guest.id)
    assert_equal [ @entry.id, 12, @guest.id ], [ row.schedule_entry_id, row.kilometers, row.recording.creator_id ]
  end

  test "403 not_organizer : un participant ne pointe pas les heures des autres" do
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
           params: { hours: 2.5, people: [ { user_id: @guest.id }, { user_id: @organizer.id } ] }
    end
    assert_response :forbidden
    assert_equal "not_organizer", JSON.parse(response.body).dig("error", "code")
  end

  test "un admin du hub pointe le lot même quand d'autres organisent" do
    @entry.designate_organizers!([ @guest.id ])
    assert_not @entry.reload.organized_by?(@organizer)
    assert_difference -> { lignes.count }, 2 do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
           params: { hours: 2, people: [ { user_id: @organizer.id }, { user_id: @guest.id } ] }
    end
    assert_response :created
  end

  test "403 not_organizer : ni organisateur, ni admin, ni participant" do
    @entry.designate_participants!([ @organizer.id ])
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
           params: { hours: 2.5, people: [ { user_id: @guest.id } ] }
    end
    assert_response :forbidden
    assert_equal "not_organizer", JSON.parse(response.body).dig("error", "code")
  end

  test "422 time_tracking_disabled : le projet ne compte pas les heures" do
    @project.update!(time_tracking_enabled: false)
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
           params: { hours: 2.5, people: [ { user_id: @guest.id } ] }
    end
    assert_response :unprocessable_content
    assert_equal "time_tracking_disabled", JSON.parse(response.body).dig("error", "code")
  end

  test "422 meeting_state : la réunion n'est pas terminée" do
    @entry.update!(meeting_started_at: nil, meeting_ended_at: nil,
                   starts_at: 3.days.from_now, ends_at: 3.days.from_now + 1.hour)
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
         params: { hours: 2.5, people: [ { user_id: @guest.id } ] }
    assert_response :unprocessable_content
    assert_equal "meeting_state", JSON.parse(response.body).dig("error", "code")
  end

  test "422 invalid : personne hors du hub, personne du tout, ou durée nulle" do
    foreign = User.create!(email_address: "ailleurs@example.com", full_name: "Ailleurs Ourse", password: "password")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")

    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
           params: { hours: 2.5, people: [ { user_id: foreign.id } ] }
    end
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer, params: { hours: 2.5, people: [] }
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
         params: { hours: 0, people: [ { user_id: @guest.id } ] }
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")
  end

  test "tout ou rien : une seule ligne invalide n'en laisse aucune" do
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
           params: { hours: 2.5, description: "z" * 141,
                     people: [ { user_id: @organizer.id }, { user_id: @guest.id } ] }
    end
    assert_response :unprocessable_content
  end

  test "GET du recording expose de quoi préparer l'appel : participants, présents, durée" do
    @entry.meeting_presences.create!(user: @guest, last_seen_at: Time.current, attended_at: Time.current)

    get "/api/v1/recordings/#{@recording.id}", headers: @auth_organizer
    assert_response :success
    event = JSON.parse(response.body)["recording"]["event"]

    assert_equal 150, event["duration_minutes"]
    assert_equal [ @organizer.id, @guest.id ].sort, event["participants"].map { |p| p["id"] }.sort
    assert_equal [ @guest.id ], event["attendees"].map { |p| p["id"] }
  end

  test "OpenAPI documente le chemin" do
    spec = OpenapiGenerator.call
    assert spec["paths"].key?("/recordings/{recording_id}/timesheets")
    summary = spec.dig("paths", "/recordings/{recording_id}/timesheets", "post", "summary")
    assert summary.present?
    # ISC-1238 (#1242) — le lot expose la nature complète de chaque ligne.
    assert_match(/beyond_package/, summary)
  end

  # ── ISC-1237/1238 (#1242) — le hors forfait par personne, par l'API ─────────

  test "le lot accepte `beyond_package` personne par personne" do
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
         params: { hours: 2, description: "Semisto Day",
                   people: [ { user_id: @organizer.id },
                             { user_id: @guest.id, beyond_package: true } ] }
    assert_response :created

    assert_not lignes.find_by(user_id: @organizer.id).beyond_package?
    row = lignes.find_by(user_id: @guest.id)
    assert row.beyond_package?
    assert row.billable?
  end

  # Tout ou rien : le geste est transactionnel, donc une ligne contradictoire
  # refuse le LOT entier plutôt que d'écrire à moitié.
  test "hors forfait sur du Semos refuse le lot, avec sa phrase" do
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
           params: { hours: 2, description: "Semisto Day",
                     people: [ { user_id: @organizer.id },
                               { user_id: @guest.id, billable: false, beyond_package: true } ] }
    end

    assert_response :unprocessable_content
    assert_match(/facturable/, Array(JSON.parse(response.body).dig("error", "messages")).join(" "))
  end

  # ISC-1449: la correction du lot, par la même porte que la modale de l'écran.
  test "PATCH corrige le lot : met à jour, ajoute, met à la corbeille" do
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
         params: { hours: 2.5, description: "Semisto Day", people: [ { user_id: @organizer.id }, { user_id: @guest.id, kilometers: 2 } ] }
    assert_response :created

    patch "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
          params: { hours: 3, description: "Semisto Day, corrigé", people: [ { user_id: @guest.id, kilometers: 18, billable: false } ] }
    assert_response :success
    assert_equal({ "updated" => 1, "created" => 0, "trashed" => 1 }, JSON.parse(response.body))

    row = lignes.joins(:recording).merge(Recording.active).find_by!(user_id: @guest.id)
    assert_equal [ 3.0, 18, false, "Semisto Day, corrigé" ], [ row.hours.to_f, row.kilometers, row.billable?, row.description ]
    assert_nil lignes.joins(:recording).merge(Recording.active).find_by(user_id: @organizer.id), "the unticked person's line is in the trash"
  end

  test "PATCH : un participant corrige sa ligne sans toucher celle des autres" do
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer,
         params: { hours: 2, people: [ { user_id: @organizer.id }, { user_id: @guest.id } ] }
    patch "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
          params: { hours: 3, people: [ { user_id: @guest.id } ] }
    assert_response :success
    assert_equal({ "updated" => 1, "created" => 0, "trashed" => 0 }, JSON.parse(response.body))
    active = lignes.merge(Recording.active)
    assert_equal 3.0, active.find_by!(user_id: @guest.id).hours.to_f
    assert_equal 2.0, active.find_by!(user_id: @organizer.id).hours.to_f, "the organizer's line is untouched"
  end

  test "PATCH : un participant ne corrige pas les heures des autres (403 not_organizer)" do
    patch "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
          params: { hours: 2, people: [ { user_id: @organizer.id } ] }
    assert_response :forbidden
    assert_equal "not_organizer", JSON.parse(response.body).dig("error", "code")
  end

  test "PATCH : personne de coché est un 422 invalid" do
    patch "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_organizer, params: { hours: 2, people: [] }
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")
  end
end
