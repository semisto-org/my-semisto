require "test_helper"

# #1140 — POINTER LES HEURES DE TOUS LES PARTICIPANTS par l'API :
# `POST /recordings/{id}/timesheets`. Le test central est la GARDE — elle vit au
# modèle, donc un jeton parfaitement valide dont le porteur n'organise pas la
# réunion repart en 403 `not_organizer`. L'API polymorphe ne contourne pas la
# règle de l'écran, elle la traduit.
class ApiMeetingTimesheetsTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)
    @invite = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               time_tracking_enabled: true)
    [ @orga, @invite ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    debut = 7.days.ago.change(hour: 9, min: 30)
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 150.minutes),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.update!(meeting_started_at: debut, meeting_ended_at: debut + 150.minutes)
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @invite.id ])

    @auth_orga = { "Authorization" => "Bearer #{ApiToken.create!(user: @orga, hub: @hub, name: 'cli-orga').raw_token}" }
    @auth_invite = { "Authorization" => "Bearer #{ApiToken.create!(user: @invite, hub: @hub, name: 'cli-invite').raw_token}" }
  end

  def lignes = Timesheet.joins(:recording).where(recordings: { bucket_id: @project.id })

  test "POST compose une ligne par personne et rend les recordings créés" do
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
         params: { hours: 2.5, description: "Semisto Day — automne",
                   people: [ { user_id: @orga.id, kilometers: 0 },
                             { user_id: @invite.id, kilometers: 18, billable: false } ] }
    assert_response :created

    corps = JSON.parse(response.body)
    assert_equal 2, corps["recordings"].size
    assert_equal [ "Timesheet" ], corps["recordings"].map { |r| r["recordable_type"] }.uniq

    ligne = lignes.find_by(user_id: @invite.id)
    assert_equal 2.5, ligne.hours.to_f
    assert_equal 18, ligne.kilometers
    assert_not ligne.billable?
    assert_equal "Semisto Day — automne", ligne.description
    assert_equal @entry.group_timesheet_day, ligne.worked_on
    assert_equal @orga.id, ligne.recording.creator_id
  end

  # Michael, 2026-12-17 : un participant pointe SA ligne, rattachée à
  # l'événement, et rien d'autre.
  test "un participant pointe sa propre ligne, rattachée à l'événement" do
    assert_difference -> { lignes.count }, 1 do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
           params: { hours: 2.5, people: [ { user_id: @invite.id, kilometers: 12 } ] }
    end
    assert_response :created
    ligne = lignes.find_by!(user_id: @invite.id)
    assert_equal [ @entry.id, 12, @invite.id ], [ ligne.schedule_entry_id, ligne.kilometers, ligne.recording.creator_id ]
  end

  test "403 not_organizer : un participant ne pointe pas les heures des autres" do
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
           params: { hours: 2.5, people: [ { user_id: @invite.id }, { user_id: @orga.id } ] }
    end
    assert_response :forbidden
    assert_equal "not_organizer", JSON.parse(response.body).dig("error", "code")
  end

  test "un admin du hub pointe le lot même quand d'autres organisent" do
    @entry.designate_organizers!([ @invite.id ])
    assert_not @entry.reload.organized_by?(@orga)
    assert_difference -> { lignes.count }, 2 do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
           params: { hours: 2, people: [ { user_id: @orga.id }, { user_id: @invite.id } ] }
    end
    assert_response :created
  end

  test "403 not_organizer : ni organisateur, ni admin, ni participant" do
    @entry.designate_participants!([ @orga.id ])
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
           params: { hours: 2.5, people: [ { user_id: @invite.id } ] }
    end
    assert_response :forbidden
    assert_equal "not_organizer", JSON.parse(response.body).dig("error", "code")
  end

  test "422 time_tracking_disabled : le projet ne compte pas les heures" do
    @project.update!(time_tracking_enabled: false)
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
           params: { hours: 2.5, people: [ { user_id: @invite.id } ] }
    end
    assert_response :unprocessable_content
    assert_equal "time_tracking_disabled", JSON.parse(response.body).dig("error", "code")
  end

  test "422 meeting_state : la réunion n'est pas terminée" do
    @entry.update!(meeting_started_at: nil, meeting_ended_at: nil,
                   starts_at: 3.days.from_now, ends_at: 3.days.from_now + 1.hour)
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
         params: { hours: 2.5, people: [ { user_id: @invite.id } ] }
    assert_response :unprocessable_content
    assert_equal "meeting_state", JSON.parse(response.body).dig("error", "code")
  end

  test "422 invalid : personne hors du hub, personne du tout, ou durée nulle" do
    etranger = User.create!(email_address: "ailleurs@example.com", full_name: "Ailleurs Ourse", password: "password")
    Membership.create!(user: etranger, hub: hubs(:catalunya), role: "member")

    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
           params: { hours: 2.5, people: [ { user_id: etranger.id } ] }
    end
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga, params: { hours: 2.5, people: [] }
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
         params: { hours: 0, people: [ { user_id: @invite.id } ] }
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")
  end

  test "tout ou rien : une seule ligne invalide n'en laisse aucune" do
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
           params: { hours: 2.5, description: "z" * 141,
                     people: [ { user_id: @orga.id }, { user_id: @invite.id } ] }
    end
    assert_response :unprocessable_content
  end

  test "GET du recording expose de quoi préparer l'appel : participants, présents, durée" do
    @entry.meeting_presences.create!(user: @invite, last_seen_at: Time.current, attended_at: Time.current)

    get "/api/v1/recordings/#{@recording.id}", headers: @auth_orga
    assert_response :success
    event = JSON.parse(response.body)["recording"]["event"]

    assert_equal 150, event["duration_minutes"]
    assert_equal [ @orga.id, @invite.id ].sort, event["participants"].map { |p| p["id"] }.sort
    assert_equal [ @invite.id ], event["attendees"].map { |p| p["id"] }
  end

  test "OpenAPI documente le chemin" do
    spec = OpenapiGenerator.call
    assert spec["paths"].key?("/recordings/{recording_id}/timesheets")
    resume = spec.dig("paths", "/recordings/{recording_id}/timesheets", "post", "summary")
    assert resume.present?
    # ISC-1238 (#1242) — le lot expose la nature complète de chaque ligne.
    assert_match(/beyond_package/, resume)
  end

  # ── ISC-1237/1238 (#1242) — le hors forfait par personne, par l'API ─────────

  test "le lot accepte `beyond_package` personne par personne" do
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
         params: { hours: 2, description: "Semisto Day",
                   people: [ { user_id: @orga.id },
                             { user_id: @invite.id, beyond_package: true } ] }
    assert_response :created

    assert_not lignes.find_by(user_id: @orga.id).beyond_package?
    ligne = lignes.find_by(user_id: @invite.id)
    assert ligne.beyond_package?
    assert ligne.billable?
  end

  # Tout ou rien : le geste est transactionnel, donc une ligne contradictoire
  # refuse le LOT entier plutôt que d'écrire à moitié.
  test "hors forfait sur du Semos refuse le lot, avec sa phrase" do
    assert_no_difference -> { lignes.count } do
      post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
           params: { hours: 2, description: "Semisto Day",
                     people: [ { user_id: @orga.id },
                               { user_id: @invite.id, billable: false, beyond_package: true } ] }
    end

    assert_response :unprocessable_content
    assert_match(/facturable/, Array(JSON.parse(response.body).dig("error", "messages")).join(" "))
  end

  # ISC-1449: la correction du lot, par la même porte que la modale de l'écran.
  test "PATCH corrige le lot : met à jour, ajoute, met à la corbeille" do
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
         params: { hours: 2.5, description: "Semisto Day", people: [ { user_id: @orga.id }, { user_id: @invite.id, kilometers: 2 } ] }
    assert_response :created

    patch "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
          params: { hours: 3, description: "Semisto Day, corrigé", people: [ { user_id: @invite.id, kilometers: 18, billable: false } ] }
    assert_response :success
    assert_equal({ "updated" => 1, "created" => 0, "trashed" => 1 }, JSON.parse(response.body))

    ligne = lignes.joins(:recording).merge(Recording.active).find_by!(user_id: @invite.id)
    assert_equal [ 3.0, 18, false, "Semisto Day, corrigé" ], [ ligne.hours.to_f, ligne.kilometers, ligne.billable?, ligne.description ]
    assert_nil lignes.joins(:recording).merge(Recording.active).find_by(user_id: @orga.id), "the unticked person's line is in the trash"
  end

  test "PATCH : un participant corrige sa ligne sans toucher celle des autres" do
    post "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga,
         params: { hours: 2, people: [ { user_id: @orga.id }, { user_id: @invite.id } ] }
    patch "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
          params: { hours: 3, people: [ { user_id: @invite.id } ] }
    assert_response :success
    assert_equal({ "updated" => 1, "created" => 0, "trashed" => 0 }, JSON.parse(response.body))
    actives = lignes.merge(Recording.active)
    assert_equal 3.0, actives.find_by!(user_id: @invite.id).hours.to_f
    assert_equal 2.0, actives.find_by!(user_id: @orga.id).hours.to_f, "the organizer's line is untouched"
  end

  test "PATCH : un participant ne corrige pas les heures des autres (403 not_organizer)" do
    patch "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_invite,
          params: { hours: 2, people: [ { user_id: @orga.id } ] }
    assert_response :forbidden
    assert_equal "not_organizer", JSON.parse(response.body).dig("error", "code")
  end

  test "PATCH : personne de coché est un 422 invalid" do
    patch "/api/v1/recordings/#{@recording.id}/timesheets", headers: @auth_orga, params: { hours: 2, people: [] }
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")
  end
end
