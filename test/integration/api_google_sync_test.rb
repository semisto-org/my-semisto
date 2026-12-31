require "test_helper"

# G1 Phase 14 (ISC-1088, #1172) — LA POUSSÉE GOOGLE PAR LA SPINE.
#
# Parité de geste : l'API appelle le MÊME service que l'écran, donc la bascule
# du hub, la lecture de la configuration et le choix créer/mettre-à-jour ne sont
# écrits qu'une fois. Un jeton ne contourne rien — et les refus se distinguent
# parce qu'ils appellent des gestes différents. Google est toujours doublé :
# aucun appel réseau.
class ApiGoogleSyncTest < ActionDispatch::IntegrationTest
  setup do
    @organisateur = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination API", kind: "circle",
                               creator: @organisateur, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now,
                                                                  location: "Les 4 Sources"),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
  end

  def auth(user = @organisateur)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  # ── LES REFUS ───────────────────────────────────────────────────────────────

  test "sans jeton, rien" do
    post "/api/v1/recordings/#{@recording.id}/google_sync"
    assert_response :unauthorized
  end

  test "sans le scope projecto, 403" do
    token = ApiToken.create!(user: @organisateur, hub: @hub, name: "sans scope", scopes: %w[academio])
    post "/api/v1/recordings/#{@recording.id}/google_sync",
         headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  test "un recording d'un autre hub : 404, jamais un 403 qui confirmerait l'existence" do
    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Ailleurs", kind: "circle",
                                   creator: @organisateur, access: "all_access")
    other_schedule = other_project.install_tool!(kind: "schedule", name: "Agenda",
                                                creator: @organisateur).root_recording
    elsewhere = Recording.compose!(bucket: other_project, creator: @organisateur, parent: other_schedule,
                                  recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Ailleurs")

    post "/api/v1/recordings/#{elsewhere.id}/google_sync", headers: auth
    assert_response :not_found
  end

  test "ce qui n'est pas un événement : 422 not_a_schedule_entry" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces",
                                   creator: @organisateur).root_recording
    post "/api/v1/recordings/#{board.id}/google_sync", headers: auth
    assert_response :unprocessable_content
    assert_equal "not_a_schedule_entry", JSON.parse(response.body).dig("error", "code")
  end

  test "bascule éteinte : 409 google_sync_disabled, et rien n'est poussé" do
    post "/api/v1/recordings/#{@recording.id}/google_sync", headers: auth
    assert_response :conflict
    assert_equal "google_sync_disabled", JSON.parse(response.body).dig("error", "code")
    assert_nil @entry.reload.google_event_id
  end

  test "allumée mais pas configurée : 422 google_not_configured, avec la liste NOMMÉE de ce qui manque" do
    GoogleCalendarSync.store!(@hub, true)
    post "/api/v1/recordings/#{@recording.id}/google_sync", headers: auth
    assert_response :unprocessable_content
    error = JSON.parse(response.body)["error"]
    assert_equal "google_not_configured", error["code"]
    assert error["missing"].any?, "diagnostiquer la prod doit tenir en UNE requête"
    assert(error["missing"].any? { |m| m.include?("GOOGLE_MEET_CLIENT_ID") })
  end

  test "Google refuse : 502 avec SA raison, jamais un secret" do
    GoogleCalendarSync.store!(@hub, true)
    refusal = ->(*) { raise GoogleCalendar::ApiError.new("403 Domain policy", code: "PERMISSION_DENIED") }
    stub_singleton(GoogleCalendar, :pousser!, refusal) do
      post "/api/v1/recordings/#{@recording.id}/google_sync", headers: auth
    end
    assert_response :bad_gateway
    assert_equal "google_calendar_error", JSON.parse(response.body).dig("error", "code")
  end

  test "un membre du hub qui n'organise pas : 403 organizers_only, et rien n'est poussé" do
    GoogleCalendarSync.store!(@hub, true)
    @entry.designate_organizers!([ @organisateur.id ])
    calls = 0
    sprout = ->(*) { calls += 1 }
    stub_singleton(GoogleCalendar, :pousser!, sprout) do
      post "/api/v1/recordings/#{@recording.id}/google_sync", headers: auth(users(:two))
    end
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
    assert_equal 0, calls, "aucune invitation ne doit repartir"
  end

  test "au-delà de 10 poussées en 10 minutes par personne : 429 nommé, en français" do
    GoogleMeet::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    GoogleCalendarSync.store!(@hub, true)
    stub_singleton(GoogleCalendar, :pousser!, ->(*, **) { true }) do
      10.times do
        post "/api/v1/recordings/#{@recording.id}/google_sync", headers: auth
        assert_response :success
      end
      post "/api/v1/recordings/#{@recording.id}/google_sync", headers: auth
    end
    assert_response :too_many_requests
    body = JSON.parse(response.body)
    assert_equal "rate_limited", body.dig("error", "code")
    assert_equal "Trop de poussées vers Google Agenda d'affilée. Réessaie dans quelques minutes.", body.dig("error", "message")
  ensure
    GoogleMeet::Cadence.backend = nil
  end

  test "en prise d'identité : annuler, rétablir et pousser vers Google sont refusés" do
    GoogleCalendarSync.store!(@hub, true)
    superadmin = users(:two)
    superadmin.update!(superadmin: true)
    sign_in_as superadmin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @organisateur.id, hub_id: @hub.id }
    assert_equal @organisateur, ImpersonationSession.order(:id).last.target_user

    calls = 0
    stub_singleton(GoogleCalendar, :pousser!, ->(*) { calls += 1 }) do
      [ [ :post, "google_sync" ], [ :post, "cancel" ], [ :delete, "cancel" ] ].each do |verb, action|
        send(verb, "/api/v1/recordings/#{@recording.id}/#{action}", headers: { "Origin" => "http://www.example.com" })
        assert_response :forbidden, "#{verb} #{action}"
        assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code"), "#{verb} #{action}"
      end
    end
    assert_equal 0, calls
    assert_not @entry.reload.cancelled?
  end

  # ── LE CAS NOMINAL ──────────────────────────────────────────────────────────

  test "200 nominal : le push part, et le recording sérialisé porte l'état" do
    GoogleCalendarSync.store!(@hub, true)
    sprout = ->(entry, **) { entry.update_columns(google_event_id: "google-event-1") }
    stub_singleton(GoogleCalendar, :pousser!, sprout) do
      post "/api/v1/recordings/#{@recording.id}/google_sync", headers: auth
    end
    assert_response :success
    event = JSON.parse(response.body).dig("recording", "event")
    assert_equal "google-event-1", event["google_event_id"]
    assert_equal "synced", event["google_sync_state"]
  end

  # ── LA SÉRIALISATION, HORS DU GESTE ─────────────────────────────────────────

  test "l'état se lit sur n'importe quelle lecture d'événement, sans rien pousser" do
    get "/api/v1/recordings/#{@recording.id}", headers: auth
    assert_response :success
    event = JSON.parse(response.body).dig("recording", "event")
    assert_equal "off", event["google_sync_state"], "bascule éteinte : off"
    assert_nil event["google_event_id"]
  end

  # ── L'OPENAPI SERVI ─────────────────────────────────────────────────────────

  test "le geste est déclaré dans l'OpenAPI servi, et le gate de complétude reste vert" do
    get "/api/v1/openapi", headers: auth
    assert_response :success
    path = JSON.parse(response.body).dig("paths", "/recordings/{id}/google_sync", "post")
    assert path.present?, "la poussée Google doit être documentée dans l'OpenAPI"
    assert_match(/google_sync_disabled/, path["summary"])
    assert_match(/google_not_configured/, path["summary"])
    assert_match(/ONE WAY ONLY/, path["summary"], "le sens unique se lit dans le contrat, pas seulement dans le code")
  end
end
