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
    @un = users(:one)
    @deux = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Chantier nord", kind: "circle", creator: @un)
    @project.project_memberships.create!(user: @un)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @un).root_recording
    @audio = deposer("voice-note.webm")
    @auth = { "Authorization" => "Bearer #{ApiToken.create!(user: @un, hub: @hub, name: 'cli-un').raw_token}" }
    # @deux est membre du HUB mais pas du PROJET : c'est exactement le cas que
    # `ProjectWriteGuarded` doit refuser, jeton parfaitement valide compris.
    @auth_deux = { "Authorization" => "Bearer #{ApiToken.create!(user: @deux, hub: @hub, name: 'cli-deux').raw_token}" }
  end

  # ── LANCER ────────────────────────────────────────────────────────────────

  test "POST lance la transcription et met UN job sur la queue partagée" do
    assert_enqueued_with(job: UploadTranscriptionJob, queue: "transcription") do
      post "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    end
    assert_response :created

    corps = JSON.parse(response.body)["transcript"]
    assert_equal "pending", corps["status"]
    assert_nil corps["document_id"]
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
      post "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth_deux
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
    transcription = UploadTranscription.lancer!(upload: @audio.recordable, by: @un)
    transcription.start_processing!
    transcription.plan_slices!([ { "index" => 0, "start" => 0, "end" => 10 },
                                 { "index" => 1, "start" => 10, "end" => 20 } ], duration_seconds: 20)
    transcription.slice_done!(0, segments: [], turns: [], embeddings: {}, seconds: 4)

    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    assert_response :success
    corps = JSON.parse(response.body)["transcript"]
    assert_equal "processing", corps["status"]
    assert_equal 1, corps["slices_done"]
    assert_equal 2, corps["slices_total"]
    assert_nil corps["document_id"]

    transcription.mark_ready!(lines: [ { "speaker" => "s0", "text" => "Bonjour." },
                                       { "speaker" => "s1", "text" => "Salut." } ])

    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    corps = JSON.parse(response.body)["transcript"]
    assert_equal "ready", corps["status"]
    assert_equal transcription.reload.document_id, corps["document_id"]
    assert_equal transcription.document.recording.id, corps["document_recording_id"]
    assert_equal 2, corps["voices_total"]
    assert_equal 2, corps["lines"].size
  end

  test "GET dit la phrase d'un échec, depuis quand ça tourne, et liste les documents des transcriptions prêtes" do
    premiere = UploadTranscription.lancer!(upload: @audio.recordable, by: @un)
    premiere.mark_ready!(lines: [ { "speaker" => "s0", "text" => "Bonjour." } ])
    seconde = UploadTranscription.lancer!(upload: @audio.recordable, by: @un)
    seconde.mark_failed!(:whisper_failed, "sortie brute")

    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    corps = JSON.parse(response.body)
    assert_equal "failed", corps["transcript"]["status"]
    assert_equal I18n.t("upload_transcription.echec.whisper_failed"), corps["transcript"]["failure_message"]
    assert_nil corps["transcript"]["processing_elapsed_seconds"]
    assert_equal [ premiere.reload.document.recording.id ], corps["documents"].map { _1["document_recording_id"] }
  end

  test "le DÉTAIL technique d'un échec est réservé aux admins du hub" do
    transcription = UploadTranscription.lancer!(upload: @audio.recordable, by: @un)
    transcription.mark_failed!(:whisper_failed, "sortie brute de whisper-cli")

    @hub.memberships.find_by(user: @un).update_column(:role, "member")
    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    assert_nil JSON.parse(response.body)["transcript"]["error_detail"]
    assert_equal "whisper_failed", JSON.parse(response.body)["transcript"]["error_code"]

    @hub.memberships.find_by(user: @un).update!(role: "admin")
    get "/api/v1/uploads/#{@audio.id}/transcript", headers: @auth
    assert_equal "sortie brute de whisper-cli", JSON.parse(response.body)["transcript"]["error_detail"]
  end

  # ── Isolation hub ────────────────────────────────────────────────────────

  test "un fichier d'un autre hub est introuvable, POST comme GET" do
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @un)
    ailleurs.project_memberships.create!(user: @un)
    coffre = ailleurs.install_tool!(kind: "vault", name: "Docs", creator: @un).root_recording
    etranger = Recording.compose!(bucket: ailleurs, creator: @un, parent: coffre,
                                  recordable: Upload.new, title: "ailleurs.webm")

    get "/api/v1/uploads/#{etranger.id}/transcript", headers: @auth
    assert_response :not_found
    post "/api/v1/uploads/#{etranger.id}/transcript", headers: @auth
    assert_response :not_found
  end

  # ── L'OpenAPI SERVI expose les nouveaux chemins ──────────────────────────

  test "les deux chemins sont dans l'OpenAPI généré et servi" do
    get "/api/v1/openapi", headers: @auth
    assert_response :success
    spec = JSON.parse(response.body)

    chemin = spec["paths"]["/uploads/{upload_id}/transcript"]
    assert chemin.present?, "le chemin doit être dans l'OpenAPI SERVI, pas seulement dans le générateur"
    assert chemin.key?("get")
    assert chemin.key?("post")
  end

  private

    def deposer(filename)
      recording = Recording.compose!(bucket: @project, creator: @un, parent: @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)), filename: filename)
      recording
    end
end
