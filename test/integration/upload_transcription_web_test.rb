require "test_helper"

# Docs & Files (ISC-1293→1300/1303, #1259) — LA PAGE D'UN FICHIER, côté web.
#
# Ce que ce banc épingle, et qui ne se voit nulle part ailleurs : la PLACE de
# l'action (au-dessus de « Renommer ou annoter ce fichier », demande Michael du
# 2026-09-16), son absence sur ce qui n'a pas de son, et le fait qu'un second
# clic ne met JAMAIS un second job en file.
class UploadTranscriptionWebTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier nord", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @audio = deposer("voice-note.webm")
    @image = deposer("avatar.png")
  end

  # ── ISC-1293 — OÙ L'ACTION SE TROUVE, ET OÙ ELLE NE SE TROUVE PAS ─────────

  test "l'action est rendue AU-DESSUS de « Renommer ou annoter ce fichier »" do
    get upload_path(@audio, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=upload-transcription]", 1
    assert_select "[data-testid=upload-transcribe]", 1

    place_action = response.body.index("upload-transcribe")
    place_edition = response.body.index("upload-edit")
    assert place_action < place_edition,
           "l'action de transcription se lit AVANT le bloc d'édition, pas après"
  end

  test "une image ne propose rien à transcrire" do
    get upload_path(@image, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=upload-transcription]", 0
    assert_select "[data-testid=upload-transcribe]", 0
  end

  test "les libellés sont en français, aucun anglais Basecamp verbatim" do
    get upload_path(@audio, ancienne: 1)
    assert_select "[data-testid=upload-transcribe]", text: /Transcrire ce fichier audio/
  end

  # ── ISC-1294/1295 — LANCER, ET NE JAMAIS DOUBLER ─────────────────────────

  test "le clic crée la transcription et met UN job en file" do
    assert_difference -> { UploadTranscription.count }, 1 do
      assert_enqueued_with(job: UploadTranscriptionJob, queue: "transcription") do
        post upload_transcript_path(@audio)
      end
    end
    assert_redirected_to upload_path(@audio)
    assert_equal I18n.t("upload_transcription.flash_lancee"), flash[:notice]
    assert @audio.recordable.transcriptions.sole.pending?
  end

  test "un second clic pendant que ça tourne est un refus NOMMÉ — jamais un second job" do
    post upload_transcript_path(@audio)

    assert_no_difference -> { UploadTranscription.count } do
      assert_no_enqueued_jobs(only: UploadTranscriptionJob) do
        post upload_transcript_path(@audio)
      end
    end
    assert_equal I18n.t("upload_transcription.erreur_en_cours"), flash[:alert]
  end

  test "pendant le travail, la pastille dit l'état et l'action est inactive" do
    post upload_transcript_path(@audio)
    transcription = @audio.recordable.transcriptions.sole
    transcription.start_processing!
    transcription.plan_slices!([ { "index" => 0, "start" => 0, "end" => 10 },
                                 { "index" => 1, "start" => 10, "end" => 20 } ], duration_seconds: 20)

    get upload_path(@audio, ancienne: 1)
    assert_select "[data-testid=upload-transcript-status]", text: /tranche 1 sur 2/
    assert_select "[data-testid=upload-transcribe-disabled]", 1
    assert_select "[data-testid=upload-transcribe]", 0
  end

  test "transcrire un PDF est refusé, nommément" do
    pdf = deposer("document.pdf")

    assert_no_difference -> { UploadTranscription.count } do
      post upload_transcript_path(pdf)
    end
    assert_equal I18n.t("upload_transcription.erreur_type"), flash[:alert]
  end

  # ── ISC-1299 — RELANCER APRÈS UN ÉCHEC ───────────────────────────────────

  test "après un échec, la page dit CE QUI a raté et propose de relancer" do
    transcription = UploadTranscription.lancer!(upload: @audio.recordable, by: @user)
    transcription.mark_failed!(:whisper_failed, "code de sortie 1")

    get upload_path(@audio, ancienne: 1)
    assert_select "[data-testid=upload-transcript-failed-reason]",
                  text: /reconnaissance de la parole/
    assert_select "[data-testid=upload-transcribe-retry]", 1

    assert_no_difference -> { UploadTranscription.count } do
      assert_enqueued_with(job: UploadTranscriptionJob) { post retry_upload_transcript_path(@audio) }
    end
    assert transcription.reload.pending?, "relancer repart de la MÊME transcription, donc du travail acquis"
  end

  test "après une indisponibilité, la page le dit et nomme ce qui manque" do
    transcription = UploadTranscription.lancer!(upload: @audio.recordable, by: @user)
    transcription.mark_unavailable!(detail: "whisper-cli, python")

    get upload_path(@audio, ancienne: 1)
    assert_select "[data-testid=upload-transcript-unavailable]", text: /whisper-cli/
    assert_select "[data-testid=upload-transcribe-retry]", 1
  end

  test "relancer un fichier jamais transcrit est refusé, nommément" do
    post retry_upload_transcript_path(@audio)
    assert_equal I18n.t("upload_transcription.erreur_rien_a_relancer"), flash[:alert]
  end

  # ── ISC-1300 — PRÊTE : VOIR LE DOCUMENT, PUIS RETRANSCRIRE ───────────────

  test "prête : la pastille mène au document, et l'action devient « Retranscrire »" do
    transcription = prete!

    get upload_path(@audio, ancienne: 1)
    assert_select "a[data-testid=upload-transcript-document][href=?]",
                  document_path(transcription.document.recording), 1
    assert_select "[data-testid=upload-retranscribe]", 1
    assert_select "[data-testid=upload-transcribe]", 0
  end

  test "retranscrire crée une SECONDE transcription, et le fichier les liste" do
    premiere = prete!

    assert_difference -> { UploadTranscription.count }, 1 do
      post upload_transcript_path(@audio)
    end
    # `reload` : l'association porte encore l'état d'avant la requête, et la
    # seconde transcription est née DANS la requête — sans ça, on marquerait
    # « prête » celle qui l'était déjà, et la liste n'aurait qu'une entrée.
    seconde = @audio.recordable.transcriptions.reload.first
    assert_not_equal premiere.id, seconde.id
    seconde.mark_ready!(lines: [ { "speaker" => "s0", "text" => "Seconde passe." } ])

    get upload_path(@audio, ancienne: 1)
    assert_select "[data-testid=upload-transcript-list] [data-testid=upload-transcript-list-item]", 2
    liens = css_select("[data-testid=upload-transcript-list-item]").map { |a| a["href"] }
    assert_equal [ document_path(seconde.reload.document.recording),
                   document_path(premiere.document.recording) ], liens,
                 "la plus récente en premier"
  end

  # ── ISC-1298 — LA LIGNE DE « HEY ! », RENDUE ─────────────────────────────

  test "la notification « prête » se lit dans « Hey ! » et mène au document" do
    transcription = prete!

    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-item]", minimum: 1
    assert_select "a[href=?]", open_notification_path(Notification.where(kind: "upload_transcript_ready").sole)
    assert_includes response.body, I18n.t("notifications.kinds.upload_transcript_ready")
    assert_includes response.body, transcription.document.recording.title
  end

  test "la notification d'échec porte la phrase dérivée du code, jamais une trace nue" do
    transcription = UploadTranscription.lancer!(upload: @audio.recordable, by: @user)
    transcription.mark_failed!(:ffmpeg_failed, "ffmpeg: Invalid data found when processing input")

    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-transcript-hint]", text: /Réexporte-le en MP3 ou en WAV/
    assert_not_includes response.body, "Invalid data found when processing input",
                        "la sortie brute d'un binaire ne s'affiche pas dans une ligne de notification"
  end

  # ── La frame des affordances : une requête ordinaire, gardée comme la page ─

  test "la frame des actions est servie à qui voit le fichier, et refusée ailleurs" do
    get actions_upload_transcript_path(@audio)
    assert_response :success
    assert_select "turbo-frame[id=?]",
                  ActionView::RecordIdentifier.dom_id(@audio.recordable, :upload_transcription_actions), 1

    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @user)
    coffre = ailleurs.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    etranger = Recording.compose!(bucket: ailleurs, creator: @user, parent: coffre,
                                  recordable: Upload.new, title: "ailleurs.webm")
    get actions_upload_transcript_path(etranger)
    assert_response :not_found
  end

  # ── ISC-1294 — LA GARDE D'ÉCRITURE, AU MODÈLE ────────────────────────────

  test "un membre du hub qui n'est pas du projet ne lance rien : 403" do
    etranger = User.create!(first_name: "Yann", last_name: "Dupuis",
                            email_address: "yann-#{SecureRandom.hex(4)}@example.com",
                            password: "motdepasse", kind: "human")
    @hub.memberships.create!(user: etranger, role: "member")
    sign_in_as etranger
    post switch_hub_path(@hub)

    assert_no_difference -> { UploadTranscription.count } do
      post upload_transcript_path(@audio)
    end
    assert_response :forbidden
  end

  private

    def deposer(filename)
      recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                     recordable: Upload.new, title: filename)
      recording.recordable.file.attach(
        io: File.open(Rails.root.join("test/fixtures/files", filename)), filename: filename)
      recording
    end

    def prete!
      transcription = UploadTranscription.lancer!(upload: @audio.recordable, by: @user)
      transcription.mark_ready!(lines: [ { "speaker" => "s0", "text" => "Première passe." } ])
      transcription.reload
    end
end
