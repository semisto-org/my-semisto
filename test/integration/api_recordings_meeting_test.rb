require "test_helper"

# Phase 12 T1 (ISC-818/822) — le statut de réunion PAR L'API : les transitions
# passent par le modèle, donc la garde organisateur tient aussi pour un jeton —
# l'API polymorphe ne contourne pas la règle spine. Et le serializer expose le
# type + les deux horodatages.
class ApiRecordingsMeetingTest < ActionDispatch::IntegrationTest
  setup do
    @organisateur = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organisateur, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organisateur.id ])
  end

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  # ── La garde organisateur tient PAR L'API ────────────────────────────────────

  test "un jeton de non-organisateur reçoit 403 et rien ne bouge" do
    post "/api/v1/recordings/#{@recording.id}/meeting_start", headers: auth(@participant)
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
    assert_nil @entry.reload.meeting_started_at

    @entry.start_meeting!(@organisateur)
    post "/api/v1/recordings/#{@recording.id}/meeting_end", headers: auth(@participant)
    assert_response :forbidden
    assert_nil @entry.reload.meeting_ended_at
  end

  test "un organisateur démarre puis termine ; la réponse porte les horodatages" do
    post "/api/v1/recordings/#{@recording.id}/meeting_start", headers: auth(@organisateur)
    assert_response :success
    event = JSON.parse(response.body).dig("recording", "event")
    assert_not_nil event["meeting_started_at"]
    assert_nil event["meeting_ended_at"]
    assert_not_nil @entry.reload.meeting_started_at

    post "/api/v1/recordings/#{@recording.id}/meeting_end", headers: auth(@organisateur)
    assert_response :success
    event = JSON.parse(response.body).dig("recording", "event")
    assert_not_nil event["meeting_ended_at"]
  end

  test "une transition illégale répond 422 meeting_state" do
    post "/api/v1/recordings/#{@recording.id}/meeting_end", headers: auth(@organisateur)
    assert_response :unprocessable_content
    assert_equal "meeting_state", JSON.parse(response.body).dig("error", "code")

    @entry.start_meeting!(@organisateur)
    post "/api/v1/recordings/#{@recording.id}/meeting_start", headers: auth(@organisateur)
    assert_response :unprocessable_content
  end

  test "sur autre chose qu'un événement : 422 schedule_entry_only" do
    board = Recording.compose!(bucket: @project, creator: @organisateur,
                               recordable: MessageBoard.new, title: "Board")
    post "/api/v1/recordings/#{board.id}/meeting_start", headers: auth(@organisateur)
    assert_response :unprocessable_content
    assert_equal "schedule_entry_only", JSON.parse(response.body).dig("error", "code")
  end

  test "sans jeton : 401" do
    post "/api/v1/recordings/#{@recording.id}/meeting_start"
    assert_response :unauthorized
  end

  # ── Type de réunion par l'API (ISC-822) ──────────────────────────────────────

  test "PATCH meeting_type_name retrouve un type existant ; le serializer l'expose ; vide le retire" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    patch "/api/v1/recordings/#{@recording.id}", params: { meeting_type_name: "semisto day" },
          headers: auth(@organisateur)
    assert_response :success
    event = JSON.parse(response.body).dig("recording", "event")
    assert_equal({ "id" => type.id, "name" => "Semisto Day" }, event["meeting_type"])

    patch "/api/v1/recordings/#{@recording.id}", params: { meeting_type_id: "" },
          headers: auth(@organisateur)
    assert_response :success
    assert_nil @entry.reload.meeting_type_id
  end

  # 2026-11-27 (Michael) — un nom inconnu ne crée PLUS de type : les types se
  # gèrent dans les Réglages du hub (admins).
  test "PATCH meeting_type_name inconnu : 422 unknown_meeting_type, aucun type créé" do
    assert_no_difference -> { MeetingType.count } do
      patch "/api/v1/recordings/#{@recording.id}", params: { meeting_type_name: "Type inventé" },
            headers: auth(@organisateur)
    end
    assert_response :unprocessable_content
    assert_equal "unknown_meeting_type", JSON.parse(response.body).dig("error", "code")
    assert_nil @entry.reload.meeting_type_id
  end

  test "un meeting_type_id d'un AUTRE hub ne pose rien — l'isolation tient par l'API" do
    intruder = hubs(:catalunya).meeting_types.create!(name: "Semisto Day")
    patch "/api/v1/recordings/#{@recording.id}", params: { meeting_type_id: intruder.id },
          headers: auth(@organisateur)
    assert_response :success
    assert_nil @entry.reload.meeting_type_id
  end

  # ── #1010 — le repli « sans organisateur désigné » PAR L'API ─────────────────
  # La règle vit au modèle ; l'API la TRADUIT, sans en réimplémenter un mot. Ce
  # qui se prouve ici, c'est que le refus nommé (`403 organizers_only`) sort
  # toujours pour ceux à qui il est dû, et cesse de sortir pour le créateur d'un
  # événement que personne n'organise — le cas de 1082 événements de prod.

  # Une réunion PASSÉE, jamais démarrée, sans aucun organisateur : l'événement
  # typique de prod. `@participant` (users(:two), simple membre du hub) la
  # compose, donc en est le créateur.
  def orpheline
    @orpheline ||= Recording.compose!(bucket: @project, creator: @participant, parent: @schedule,
                                      recordable: ScheduleEntry.new(starts_at: 15.days.ago.change(hour: 18),
                                                                    ends_at: 15.days.ago.change(hour: 20)),
                                      title: "CA du 17 août")
  end

  test "sans organisateur désigné, le jeton du créateur rattrape la réunion" do
    assert_empty orpheline.recordable.organizer_ids

    post "/api/v1/recordings/#{orpheline.id}/meeting_held", headers: auth(@participant)
    assert_response :success
    event = JSON.parse(response.body).dig("recording", "event")
    assert_not_nil event["meeting_ended_at"]
    assert orpheline.recordable.reload.meeting_ended?
  end

  test "sans organisateur désigné, un tiers qui a accès mais n'a pas créé reçoit 403 organizers_only" do
    third_party = User.create!(email_address: "tiers-api@example.com", password: "password", full_name: "Tiers")
    @hub.memberships.create!(user: third_party, role: "member")

    post "/api/v1/recordings/#{orpheline.id}/meeting_held", headers: auth(third_party)
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
    assert_nil orpheline.recordable.reload.meeting_started_at
  end

  test "dès qu'un organisateur est désigné, le créateur reçoit 403 organizers_only à son tour" do
    orpheline.recordable.designate_organizers!([ @organisateur.id ])

    post "/api/v1/recordings/#{orpheline.id}/meeting_held", headers: auth(@participant)
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
    assert_nil orpheline.recordable.reload.meeting_started_at

    # …et l'organisateur désigné, lui, passe : c'est bien la désignation qui a
    # déplacé l'autorité, pas un durcissement général.
    post "/api/v1/recordings/#{orpheline.id}/meeting_held", headers: auth(@organisateur)
    assert_response :success
  end

  test "sans organisateur désigné, un admin du hub démarre — et le compte rendu suit la même notion" do
    upcoming = Recording.compose!(bucket: @project, creator: @participant, parent: @schedule,
                                 recordable: ScheduleEntry.new(starts_at: 2.days.from_now),
                                 title: "Point d'équipe")

    post "/api/v1/recordings/#{upcoming.id}/meeting_start", headers: auth(@organisateur) # admin du hub
    assert_response :success

    # `POST /recordings/{id}/minutes` gardait la règle EN DOUBLE ; elle appelle
    # désormais le même prédicat que le reste (#1010).
    post "/api/v1/recordings/#{upcoming.id}/minutes", headers: auth(@organisateur)
    assert_response :conflict, "la réunion n'est pas terminée — un refus d'ÉTAT, pas de personne"
    assert_equal "meeting_wrong_state", JSON.parse(response.body).dig("error", "code")

    post "/api/v1/recordings/#{upcoming.id}/meeting_end", headers: auth(@organisateur)
    assert_response :success
    post "/api/v1/recordings/#{upcoming.id}/minutes", headers: auth(@participant) # le créateur
    assert_response :accepted
  end

  # ── « Cette réunion n'a pas eu lieu » ───────────────────────────────────────

  test "une réunion terminée par erreur redevient à venir ; le compte rendu reste" do
    @entry.start_meeting!(@organisateur)
    @entry.end_meeting!(@organisateur)
    @entry.update!(minutes: "<p>Brouillon</p>")

    post "/api/v1/recordings/#{@recording.id}/meeting_reset", headers: auth(@organisateur)
    assert_response :success
    @entry.reload
    assert_nil @entry.meeting_started_at
    assert_nil @entry.meeting_ended_at
    assert @entry.meeting_upcoming?
    assert_equal "Brouillon", @entry.minutes.to_plain_text.strip
  end

  test "remettre à venir : organisateurs seulement, et seulement une réunion commencée" do
    post "/api/v1/recordings/#{@recording.id}/meeting_reset", headers: auth(@organisateur)
    assert_response :unprocessable_content
    assert_equal "meeting_state", JSON.parse(response.body).dig("error", "code")

    @entry.start_meeting!(@organisateur)
    post "/api/v1/recordings/#{@recording.id}/meeting_reset", headers: auth(@participant)
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
    assert_not_nil @entry.reload.meeting_started_at
  end
  test "un·e admin du hub qui n'organise pas remet à venir une réunion terminée par erreur" do
    admin = User.create!(email_address: "admin-reunion@exemple.org", password: "secret123!", first_name: "Admin", last_name: "Fictive")
    Membership.create!(user: admin, hub: @hub, role: "admin")
    @entry.start_meeting!(@organisateur)
    @entry.end_meeting!(@organisateur)
    assert_not @entry.organized_by?(admin)

    post "/api/v1/recordings/#{@recording.id}/meeting_reset", headers: auth(admin)
    assert_response :success
    assert @entry.reload.meeting_upcoming?
  end

  test "l'écran offre « n'a pas eu lieu » à l'admin du hub, pas au simple participant" do
    admin = User.create!(email_address: "admin-ecran@exemple.org", password: "secret123!", first_name: "Admin", last_name: "Fictive")
    Membership.create!(user: admin, hub: @hub, role: "admin")
    @entry.start_meeting!(@organisateur)
    @entry.end_meeting!(@organisateur)

    assert @entry.meeting_resettable_by?(admin)
    assert_not @entry.meeting_resettable_by?(@participant)
    assert @entry.meeting_resettable_by?(@organisateur)
  end

  test "reprendre une réunion terminée trop tôt : elle redevient en cours, le démarrage reste" do
    @entry.start_meeting!(@organisateur)
    start = @entry.reload.meeting_started_at
    @entry.end_meeting!(@organisateur)

    post "/api/v1/recordings/#{@recording.id}/meeting_resume", headers: auth(@participant)
    assert_response :forbidden

    admin = User.create!(email_address: "admin-reprise@exemple.org", password: "secret123!", first_name: "Admin", last_name: "Fictive")
    Membership.create!(user: admin, hub: @hub, role: "admin")
    post "/api/v1/recordings/#{@recording.id}/meeting_resume", headers: auth(admin)
    assert_response :success
    @entry.reload
    assert @entry.meeting_running?
    assert_equal start.to_i, @entry.meeting_started_at.to_i

    post "/api/v1/recordings/#{@recording.id}/meeting_resume", headers: auth(admin)
    assert_response :unprocessable_content
    assert_equal "meeting_state", JSON.parse(response.body).dig("error", "code")
  end
end
