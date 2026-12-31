require "test_helper"

# ISC-1302 (#1259) — LA TRANSCRIPTION D'UN FICHIER PAR L'API.
#
# Le cœur du banc est la PARITÉ DES REFUS : les trois qu'un client rencontre —
# 409 en vol, 422 fichier sans son, 403 non-membre — sont ceux du modèle, pas
# des règles écrites une seconde fois dans un contrôleur d'API. Un chemin qui
# refuserait moins que l'écran serait une porte dérobée.
class ApiUploadTranscriptTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Chantier nord", kind: "circle", creator: @first_one)
    @project.project_memberships.create!(user: @first_one)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @first_one).root_recording
    @audio = deposer("voice-note.webm")
    @auth = { "Authorization" => "Bearer #{ApiToken.create!(user: @first_one, hub: @hub, name: 'cli-un').raw_token}" }
    # @deux est membre du HUB mais pas du PROJET : c'est exactement le cas que
    # `ProjectWriteGuarded` doit refuser, jeton parfaitement valide compris.
    @auth_two = { "Authorization" => "Bearer #{ApiToken.create!(user: @second_one, hub: @hub, name: 'cli-deux').raw_token}" }
  end

  # ── LANCER ────────────────────────────────────────────────────────────────

  test "POST lance la transcription et met UN job sur la queue partagée" do
    assert_enqueued_with(job: UploadTranscriptionJob, queue: "transcription") do
      post "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    end
    assert_response :created

    body = JSON.parse(response.body)["transcript"]
    assert_equal "pending", body["status"]
    assert_nil body["document_id"]
  end

  test "un second POST pendant que ça tourne sort en 409 NOMMÉ, jamais un second job" do
    post "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    assert_response :created

    assert_no_difference -> { UploadTranscription.count } do
      post "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    end
    assert_response :conflict
    assert_equal "transcript_processing", JSON.parse(response.body).dig("error", "code")
  end

  test "un fichier qui n'a pas de son sort en 422 NOMMÉ" do
    pdf = deposer("document.pdf")

    post "/api/v1/uploads/#{pdf.id}/transcript", headers: @auth
    assert_response :unprocessable_content
    assert_equal "not_transcribable", JSON.parse(response.body).dig("error", "code")
  end

  test "un porteur de jeton qui ne fait que LIRE le projet sort en 403 read_only_project" do
    assert_no_difference -> { UploadTranscription.count } do
      post "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth_two
    end
    assert_response :forbidden
    assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
  end

  test "sans jeton, rien" do
    post "/api/v1/uploads/#{@audio.id}/transcript"
    assert_response :unauthorized
  end

  # ── LIRE ──────────────────────────────────────────────────────────────────

  test "GET sur un fichier jamais transcrit sort en 404 NOMMÉ" do
    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    assert_response :not_found
    assert_equal "transcript_not_found", JSON.parse(response.body).dig("error", "code")
  end

  test "GET rend l'état, l'avancement par tranches, et le document une fois prêt" do
    transcription = UploadTranscription.launch!(upload: @audio.recordable, by: @first_one)
    transcription.start_processing!
    transcription.plan_slices!([ { "index" => 0, "start" => 0, "end" => 10 },
                                 { "index" => 1, "start" => 10, "end" => 20 } ], duration_seconds: 20)
    transcription.slice_done!(0, segments: [], turns: [], embeddings: {}, seconds: 4)

    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    assert_response :success
    body = JSON.parse(response.body)["transcript"]
    assert_equal "processing", body["status"]
    assert_equal 1, body["slices_done"]
    assert_equal 2, body["slices_total"]
    assert_nil body["document_id"]

    transcription.mark_ready!(lines: [ { "speaker" => "s0", "text" => "Bonjour." },
                                       { "speaker" => "s1", "text" => "Salut." } ])

    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    body = JSON.parse(response.body)["transcript"]
    assert_equal "ready", body["status"]
    assert_equal transcription.reload.document_id, body["document_id"]
    assert_equal transcription.document.recording.id, body["document_recording_id"]
    assert_equal 2, body["voices_total"]
    assert_equal 2, body["lines"].size
  end

  test "GET dit la phrase d'un échec, depuis quand ça tourne, et liste les documents des transcriptions prêtes" do
    first = UploadTranscription.launch!(upload: @audio.recordable, by: @first_one)
    first.mark_ready!(lines: [ { "speaker" => "s0", "text" => "Bonjour." } ])
    second = UploadTranscription.launch!(upload: @audio.recordable, by: @first_one)
    second.mark_failed!(:whisper_failed, "sortie brute")

    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    body = JSON.parse(response.body)
    assert_equal "failed", body["transcript"]["status"]
    assert_equal I18n.t("upload_transcription.echec.whisper_failed"), body["transcript"]["failure_message"]
    assert_nil body["transcript"]["processing_elapsed_seconds"]
    assert_equal [ first.reload.document.recording.id ], body["documents"].map { _1["document_recording_id"] }
  end

  test "le DÉTAIL technique d'un échec est réservé aux admins du hub" do
    transcription = UploadTranscription.launch!(upload: @audio.recordable, by: @first_one)
    transcription.mark_failed!(:whisper_failed, "sortie brute de whisper-cli")

    @hub.memberships.find_by(user: @first_one).update_column(:role, "member")
    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    assert_nil JSON.parse(response.body)["transcript"]["error_detail"]
    assert_equal "whisper_failed", JSON.parse(response.body)["transcript"]["error_code"]

    @hub.memberships.find_by(user: @first_one).update!(role: "admin")
    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    assert_equal "sortie brute de whisper-cli", JSON.parse(response.body)["transcript"]["error_detail"]
  end

  # ── Isolation hub ────────────────────────────────────────────────────────

  test "un fichier d'un autre hub est introuvable, POST comme GET" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @first_one)
    elsewhere.project_memberships.create!(user: @first_one)
    vault = elsewhere.install_tool!(kind: "vault", name: "Docs", creator: @first_one).root_recording
    foreign = Recording.compose!(bucket: elsewhere, creator: @first_one, parent: vault,
                                  recordable: Upload.new, title: "ailleurs.webm")

    get "/api/v1/uploads/#{foreign.id}/transcript", headers: @auth
    assert_response :not_found
    post "/api/v1/uploads/#{foreign.id}/transcript", headers: @auth
    assert_response :not_found
  end

  # ── L'OpenAPI SERVI expose les nouveaux chemins ──────────────────────────

  test "les deux chemins sont dans l'OpenAPI généré et servi" do
    get "/api/v1/openapi", headers: @auth
    assert_response :success
    spec = JSON.parse(response.body)

    path = spec["paths"]["/uploads/{upload_id}/transcript"]
    assert path.present?, "le chemin doit être dans l'OpenAPI SERVI, pas seulement dans le générateur"
    assert path.key?("get")
    assert path.key?("post")
  end

  private

    def deposer(filename)
      recording = Recording.compose!(bucket: @project, creator: @first_one, parent: @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)), filename: filename)
      recording
    end
end
