require "test_helper"

# Les derniers gestes de réunion portés en React : attribuer les voix d'un
# transcript, déposer l'enregistrement ou un transcript déjà fait, le mur de
# projection. Ce banc tient ce que le serveur doit à l'écran React : la lecture
# d'attribution (personnes du hub, jamais d'un autre hub), le dépôt d'audio,
# l'écoute et le fichier servis sous la frontière de la fiche, et les adresses
# v1 devenues des redirections vers l'app React.
class MeetingVoiceReactTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11)),
      title: "Réunion d'équipe")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @lecteur.id ])
    @auth = request_headers(@lecteur)
  end

  def request_headers(user, hub = @hub)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: hub, name: "cli-#{SecureRandom.hex(3)}").raw_token}" }
  end

  def base = "/api/v1/recordings/#{@recording.id}/transcript"
  def json = JSON.parse(response.body)

  def transcript!
    MeetingTranscript.drop_json!(entry: @entry, by: @organizer, contenu: [
      { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud.", "start" => 12 },
      { "speaker" => "speaker_1", "text" => "Le devis est arrivé.", "start" => 40 }
    ])
  end

  def audio
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/voice-note.webm"), "audio/webm")
  end

  # ── L'attribution : ce que l'écran lit en un appel ─────────────────────────

  test "attribution : les personnes du hub qui portent l'événement, les voix et leurs répliques" do
    transcript!
    @entry.touch_presence!(@organizer)
    get "#{base}/attribution", headers: @auth
    assert_response :success

    a = json["attribution"]
    assert_equal 2, a["transcript"]["speakers"].size
    assert_equal [ "user:#{@organizer.id}", "user:#{@lecteur.id}" ].sort, a["people"].map { |p| p["value"] }.sort
    assert_equal [ "On attaque la parcelle sud." ], a["excerpts"][a["transcript"]["speakers"].first["id"].to_s].map { |x| x["text"] }
    assert_equal "On attaque la parcelle sud.", a["transcript"]["lines"].first["text"]
  end

  test "attribution : sans transcript 404, hors mode réunion 422, autre hub refusé" do
    get "#{base}/attribution", headers: @auth
    assert_response :not_found
    assert_equal "transcript_not_found", json.dig("error", "code")

    transcript!
    other = hubs(:catalunya)
    get "#{base}/attribution", headers: request_headers(@organizer, other)
    assert_response :not_found
  end

  test "attribution : une personne sans compte créée d'un geste rejoint les contacts et reçoit la voix" do
    voice = transcript!.speakers.first
    post "#{base}/contact", headers: @auth, params: { speaker_id: voice.id, full_name: "Coralie Exemple", email: "coralie@exemple.org" }
    assert_response :success
    assert_equal voice.reload.contact_id, json.dig("contact", "id")

    get "#{base}/attribution", headers: @auth
    assert_includes json.dig("attribution", "contacts").map { |c| c["label"].downcase }, "coralie exemple"
  end

  test "attribuer à quelqu'un hors du hub est refusé, nommément" do
    voice = transcript!.speakers.first
    other = User.create!(email_address: "hors-hub@exemple.org", password: "password", kind: "human")
    patch "#{base}/voices", headers: @auth, params: { voices: { voice.id.to_s => "user:#{other.id}" } }, as: :json
    assert_response :unprocessable_content
    assert_equal "not_a_participant", json.dig("error", "code")
    assert_nil voice.reload.user_id
  end

  # ── Le dépôt, l'écoute, le fichier ─────────────────────────────────────────

  test "déposer l'enregistrement : le transcript naît en attente et le job est en file" do
    assert_enqueued_with(job: TranscriptionJob) do
      post "#{base}/audio", headers: @auth, params: { audio: audio }
    end
    assert_response :created
    assert_equal "pending", json.dig("transcript", "status")
    assert_equal true, json.dig("transcript", "audio_attached")
  end

  test "déposer l'enregistrement : sans fichier 422, pendant une transcription 409" do
    post "#{base}/audio", headers: @auth
    assert_response :unprocessable_content
    assert_equal "audio_missing", json.dig("error", "code")

    post "#{base}/audio", headers: @auth, params: { audio: audio }
    post "#{base}/audio", headers: @auth, params: { audio: audio }
    assert_response :conflict
    assert_equal "transcript_processing", json.dig("error", "code")
  end

  test "déposer un transcript déjà fait en texte brut (le contenu du fichier ou collé)" do
    post base, headers: @auth, params: { transcript: [ { "speaker" => "A", "text" => "Bonjour." } ].to_json }
    assert_response :created
    assert_equal 1, json.dig("transcript", "voices_total")

    post base, headers: @auth, params: { transcript: "{\"nope\": 1}" }
    assert_response :unprocessable_content
    assert_equal "invalid_transcript", json.dig("error", "code")
  end

  test "l'écoute redirige vers l'enregistrement" do
    MeetingTranscript.drop_audio!(entry: @entry, by: @organizer, fichier: audio)
    get "#{base}/audio", headers: @auth
    assert_response :redirect
  end

  test "le fichier se télécharge avec les noms attribués" do
    ready = transcript!
    ready.speakers.first.assign!("user:#{@organizer.id}")
    get "#{base}/download", headers: @auth
    assert_response :success
    assert_equal @organizer.display_name, JSON.parse(response.body).first["speaker_name"]
  end

  test "l'écoute sans enregistrement : 404 no_audio" do
    transcript!
    get "#{base}/audio", headers: @auth
    assert_response :not_found
    assert_equal "no_audio", json.dig("error", "code")
  end

  # ── La fiche dit ce que l'écran offre ──────────────────────────────────────

  test "la fiche : relancer après un échec avec enregistrement, détail technique aux seuls admins" do
    transcript = MeetingTranscript.drop_audio!(entry: @entry, by: @organizer, fichier: audio)
    transcript.mark_failed!("ffmpeg_failed", "moov atom not found")

    get "/api/v1/my/meetings/#{@recording.id}", headers: request_headers(@organizer)
    state = json.dig("meeting", "transcript")
    assert_equal true, state["can_retry"]
    assert_equal "moov atom not found", state["error_detail"]
    assert_equal "/app/meetings/#{@recording.id}/voices", state["voices_url"]

    get "/api/v1/my/meetings/#{@recording.id}", headers: @auth
    state = json.dig("meeting", "transcript")
    assert_equal true, state["can_retry"]
    assert_nil state["error_detail"]
  end

  # ── Les adresses v1 mènent à l'app React ───────────────────────────────────

  test "la fiche v1 d'une réunion, d'un événement, la projection et les voix redirigent vers React" do
    @entry.update!(meeting_mode: true)
    transcript!
    sign_in_as @lecteur
    post switch_hub_path(@hub)

    get schedule_entry_path(@recording)
    assert_redirected_to "/app/meetings/#{@recording.id}"
    get schedule_entry_projection_path(@recording)
    assert_redirected_to "/app/meetings/#{@recording.id}/projection"
    get voices_schedule_entry_transcript_path(@recording)
    assert_redirected_to "/app/meetings/#{@recording.id}/voices"
    get schedule_entry_transcript_path(@recording)
    assert_redirected_to "/app/meetings/#{@recording.id}"

    @entry.update!(meeting_mode: false)
    get schedule_entry_path(@recording)
    assert_redirected_to "/app/events/#{@recording.id}"
    get schedule_entry_projection_path(@recording)
    assert_response :not_found
  end

  test "la fiche v1 d'un événement d'un autre hub reste un 404, jamais une redirection" do
    sign_in_as users(:one)
    post switch_hub_path(hubs(:catalunya))
    get schedule_entry_path(@recording)
    assert_response :not_found
  end
end
