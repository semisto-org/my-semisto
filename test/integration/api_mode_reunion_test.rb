require "test_helper"

# ISC-1261 (#1255) — LE MODE RÉUNION PAR L'API.
#
# Trois choses se prouvent ici, et la troisième est le cœur du critère :
#   1. l'événement DIT son mode (`event.meeting_mode`) ;
#   2. il s'ÉCRIT à la création et à la mise à jour, avec les mêmes refus qu'à
#      l'écran — 403 hors organisateurs, 422 pendant une réunion en cours ;
#   3. les endpoints de réunion répondent **422 `not_a_meeting`** hors mode, et
#      ni 404 ni 403 : un client doit pouvoir distinguer « ça n'existe pas » et
#      « je n'ai pas le droit » de « cet événement n'est pas une réunion ».
class ApiModeReunionTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9),
                                    ends_at: 7.days.from_now.change(hour: 12)),
      title: "Journée pépinière")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @auth_orga = { "Authorization" => "Bearer #{ApiToken.create!(user: @orga, hub: @hub, name: 'cli-orga').raw_token}" }
    @auth_lecteur = { "Authorization" => "Bearer #{ApiToken.create!(user: @lecteur, hub: @hub, name: 'cli-lecteur').raw_token}" }
  end

  def evenement(body) = JSON.parse(body).dig("recording", "event")

  # ── Lecture et écriture du champ ───────────────────────────────────────────

  test "l'événement DIT son mode réunion, et il naît à true même sans la clé" do
    get "/api/v1/recordings/#{@recording.id}", headers: @auth_orga
    assert_response :success
    assert_equal true, evenement(response.body)["meeting_mode"]

    post "/api/v1/recordings", headers: @auth_orga,
         params: { type: "ScheduleEntry", project_id: @project.id, parent_id: @schedule.id,
                   title: "Sans la clé", starts_at: 2.days.from_now.iso8601, all_day: false }
    assert_response :created
    assert_equal true, evenement(response.body)["meeting_mode"],
                 "un import ou un agent qui ignore la clé compose toujours une réunion"
  end

  test "le mode réunion s'écrit à la CRÉATION" do
    post "/api/v1/recordings", headers: @auth_orga,
         params: { type: "ScheduleEntry", project_id: @project.id, parent_id: @schedule.id,
                   title: "Visite de terrain", starts_at: 2.days.from_now.iso8601, all_day: false,
                   meeting_mode: false }
    assert_response :created
    assert_equal false, evenement(response.body)["meeting_mode"]
  end

  test "le mode réunion s'écrit à la MISE À JOUR, dans les deux sens" do
    patch "/api/v1/recordings/#{@recording.id}", headers: @auth_orga, params: { meeting_mode: false }
    assert_response :success
    assert_equal false, evenement(response.body)["meeting_mode"]
    assert_not @entry.reload.meeting_mode?

    patch "/api/v1/recordings/#{@recording.id}", headers: @auth_orga, params: { meeting_mode: true }
    assert_response :success
    assert @entry.reload.meeting_mode?
  end

  test "hors organisateurs, l'écriture du mode réunion fait 403 organizers_only" do
    patch "/api/v1/recordings/#{@recording.id}", headers: @auth_lecteur, params: { meeting_mode: false }
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body)["error"]["code"]
    assert @entry.reload.meeting_mode?
  end

  test "pendant une réunion en cours, désactiver fait 422 meeting_running" do
    @entry.start_meeting!(@orga)
    patch "/api/v1/recordings/#{@recording.id}", headers: @auth_orga, params: { meeting_mode: false }
    assert_response :unprocessable_content
    assert_equal "meeting_running", JSON.parse(response.body)["error"]["code"]
    assert @entry.reload.meeting_mode?
  end

  # ── Les endpoints de réunion : 422 not_a_meeting ───────────────────────────

  test "les endpoints de réunion répondent 422 not_a_meeting hors mode — jamais 404, jamais 403" do
    Current.user = @orga
    point = @entry.agenda_items.create!(kind: "point", title: "Budget", position: 0)
    Current.user = nil
    @entry.set_meeting_mode!(false, @orga)

    appels = [
      [ :get,   "/api/v1/recordings/#{@recording.id}/agenda_items", {} ],
      [ :post,  "/api/v1/recordings/#{@recording.id}/agenda_items", { kind: "point", title: "Forgé" } ],
      [ :patch, "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}", { title: "Forgé" } ],
      [ :delete, "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}", {} ],
      [ :get,   "/api/v1/recordings/#{@recording.id}/agenda_items/#{point.id}/note", {} ],
      [ :patch, "/api/v1/recordings/#{@recording.id}/current_agenda_item", { agenda_item_id: point.id } ],
      [ :post,  "/api/v1/recordings/#{@recording.id}/minutes", {} ],
      [ :get,   "/api/v1/recordings/#{@recording.id}/transcript", {} ]
    ]
    appels.each do |verbe, chemin, params|
      send(verbe, chemin, headers: @auth_orga, params: params)
      assert_response :unprocessable_content, "#{verbe.upcase} #{chemin} doit refuser en 422"
      assert_equal "not_a_meeting", JSON.parse(response.body)["error"]["code"], "#{verbe.upcase} #{chemin}"
    end
    assert_equal "Budget", point.reload.title, "aucune écriture n'est passée"
  end

  test "les transitions de statut répondent 422 not_a_meeting hors mode" do
    @entry.set_meeting_mode!(false, @orga)

    post "/api/v1/recordings/#{@recording.id}/meeting_start", headers: @auth_orga
    assert_response :unprocessable_content
    assert_equal "not_a_meeting", JSON.parse(response.body)["error"]["code"]
    assert_nil @entry.reload.meeting_started_at
  end

  test "en mode réunion, les mêmes endpoints répondent normalement" do
    get "/api/v1/recordings/#{@recording.id}/agenda_items", headers: @auth_orga
    assert_response :success
    assert_equal [], JSON.parse(response.body)["agenda_items"]
  end
end
