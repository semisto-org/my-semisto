require "test_helper"
require "tmpdir"

# Docs & Files (ISC-1294/1298/1301, #1259) — LE JOB qui transcrit un fichier du
# coffre, sans jamais lancer un vrai binaire.
#
# Quatre choses s'y prouvent :
#   • LA SERRURE PARTAGÉE — un fichier et une réunion ne se transcrivent jamais
#     en même temps. C'est le point le plus facile à casser sans s'en rendre
#     compte : Solid Queue préfixe la clé par le NOM DE LA CLASSE du job, si
#     bien qu'un job frère qui recopie `key:` obtient une serrure DIFFÉRENTE ;
#   • L'ABSENCE DE LA CHAÎNE — état lisible, sans lever, et notifié ;
#   • L'ÉCHEC NOMMÉ — code du pipeline conservé, notification envoyée ;
#   • LE SUCCÈS — document créé, notification « prête » pointant sur lui.
class UploadTranscriptionJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @first_one = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Chantier nord", kind: "circle", creator: @first_one)
    @project.project_memberships.create!(user: @first_one)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @first_one).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @first_one, parent: @vault,
                                    recordable: Upload.new, title: "memo-vocal.webm")
    @recording.recordable.file.attach(
      io: File.open(Rails.root.join("test/fixtures/files/voice-note.webm")), filename: "memo-vocal.webm")
    @upload = @recording.recordable
    @transcription = UploadTranscription.launch!(upload: @upload, by: @first_one)
  end

  # ── LA QUEUE ET LA SERRURE ─────────────────────────────────────────────────

  test "le job vit sur la queue des transcriptions, à une seule à la fois" do
    assert_equal "transcription", UploadTranscriptionJob.new.queue_name
    assert_equal 1, UploadTranscriptionJob.concurrency_limit
  end

  test "la serrure est LA MÊME que celle des réunions — fichiers et réunions font la même queue" do
    file = UploadTranscriptionJob.new(@transcription.id).concurrency_key
    meeting = TranscriptionJob.new(0).concurrency_key

    assert file.present?
    assert_equal meeting, file,
                 "Solid Queue compose « groupe/clé » et le groupe vaut le NOM DE LA CLASSE par défaut : " \
                 "sans `group: \"TranscriptionJob\"`, un fichier et une réunion se transcriraient en parallèle"
  end

  test "la clé est CONSTANTE : deux fichiers, deux hubs, la même serrure" do
    assert_equal UploadTranscriptionJob.new(1).concurrency_key,
                 UploadTranscriptionJob.new(2).concurrency_key
  end

  test "lancer met un job en file, sur sa queue" do
    assert_enqueued_with(job: UploadTranscriptionJob, queue: "transcription") do
      UploadTranscriptionJob.perform_later(@transcription.id)
    end
  end

  # ── LA CHAÎNE ABSENTE N'EST PAS UNE PANNE (ISC-1298) ──────────────────────

  test "chaîne absente : l'état devient « indisponible », nommément, et la personne est prévenue" do
    assert_difference -> { Notification.where(kind: "upload_transcript_unavailable").count }, 1 do
      assert_nothing_raised { UploadTranscriptionJob.perform_now(@transcription.id) }
    end

    @transcription.reload
    assert @transcription.unavailable?
    assert_equal "chain_unavailable", @transcription.error_code
    assert_includes @transcription.error_detail, "whisper-cli", "ce qui manque est NOMMÉ"
    assert @transcription.audio.attached?, "le fichier reste là — relancer suffira"
    assert_nil @transcription.document, "rien n'est produit tant que rien n'est transcrit"
  end

  # ── L'ÉCHEC NOMMÉ (ISC-1298) ─────────────────────────────────────────────

  test "un échec du pipeline laisse un code, une phrase française et une notification" do
    failure = Object.new
    def failure.call = raise Transcription::Pipeline::Failure.new(:whisper_failed, "code de sortie 1")

    assert_difference -> { Notification.where(kind: "upload_transcript_failed").count }, 1 do
      with_channel_available do
        stub_singleton(Transcription::Pipeline, :new, ->(_) { failure }) do
          assert_nothing_raised { UploadTranscriptionJob.perform_now(@transcription.id) }
        end
      end
    end

    @transcription.reload
    assert @transcription.failed?
    assert_equal "whisper_failed", @transcription.error_code
    assert_equal "upload_transcription.echec.whisper_failed", @transcription.failure_key
    assert_not I18n.t(@transcription.failure_key, locale: :fr).start_with?("translation missing")
  end

  # ── LE SUCCÈS (ISC-1296/1298) ────────────────────────────────────────────

  test "succès : le document est créé, et la notification « prête » mène à LUI" do
    assert_difference -> { Notification.where(kind: "upload_transcript_ready").count }, 1 do
      with_channel_available do
        stub_singleton(Transcription::Pipeline, :new, pipeline_double) do
          UploadTranscriptionJob.perform_now(@transcription.id)
        end
      end
    end

    @transcription.reload
    assert @transcription.ready?
    document = @transcription.document
    assert document.present?
    assert_equal "Transcription : memo-vocal.webm", document.recording.title
    assert_includes document.body.to_s, "On attaque la parcelle sud."
    assert_includes document.body.to_s, "<strong>Voix 2 :</strong> Le devis est arrivé."

    notif = Notification.where(kind: "upload_transcript_ready").sole
    assert_equal @first_one, notif.recipient
    assert_nil notif.actor
    assert_equal document.recording, notif.recording
  end

  test "une transcription disparue ne fait pas planter le worker" do
    id = @transcription.id
    @transcription.destroy!
    assert_nothing_raised { UploadTranscriptionJob.perform_now(id) }
  end

  # ── ISC-1301 — LE RAMASSAGE ATTRAPE AUSSI LES FICHIERS ───────────────────

  test "un worker tué pendant la transcription d'un fichier finit en failed / worker_lost, avec notification" do
    @transcription.start_processing!
    @transcription.update!(processing_started_at: 20.hours.ago, duration_seconds: 600)

    dead = nil
    assert_difference -> { Notification.where(kind: "upload_transcript_failed").count }, 1 do
      dead = Transcription::Watchdog.balayer!
    end

    assert_includes dead, @transcription
    @transcription.reload
    assert @transcription.failed?
    assert_equal "worker_lost", @transcription.error_code
  end

  test "une transcription de fichier encore dans son plafond n'est PAS fauchée" do
    @transcription.start_processing!
    @transcription.update!(processing_started_at: 10.minutes.ago, duration_seconds: 600)

    assert_empty Transcription::Watchdog.balayer!
    assert @transcription.reload.processing?
  end

  test "le ramassage balaie les DEUX modèles dans la même passe" do
    assert_equal %w[MeetingTranscript UploadTranscription].sort,
                 Transcription::Watchdog.templates.map(&:name).sort
    assert_equal "UploadTranscriptionJob",
                 Transcription::Watchdog::JOB_CLASSES.fetch("UploadTranscription")
  end

  private

    # Le pipeline DOUBLÉ : il pose exactement ce que le vrai poserait, sans
    # toucher à un binaire. Deux voix — de quoi prouver les préfixes « Voix N ».
    def pipeline_double
      transcription = @transcription
      no = Object.new
      no.define_singleton_method(:call) do
        transcription.mark_ready!(
          lines: [ { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
                   { "speaker" => "speaker_1", "text" => "Le devis est arrivé." } ],
          embeddings: {}, duration_seconds: 900, processing_seconds: 1_200
        )
      end
      ->(_) { no }
    end

    # Une chaîne PRÉSENTE, sans installer whisper ni sherpa-onnx : de vrais
    # fichiers aux vrais chemins, et c'est la VRAIE détection qui les trouve.
    def with_channel_available
      Dir.mktmpdir("chaine") do |root|
        FileUtils.mkdir_p(File.join(root, "bin"))
        FileUtils.mkdir_p(File.join(root, "venv/bin"))
        FileUtils.mkdir_p(File.join(root, "models/sherpa-onnx-pyannote-segmentation-3-0"))
        [ "bin/whisper-cli", "venv/bin/python" ].each do |relative|
          path = File.join(root, relative)
          File.write(path, "#!/bin/sh\nexit 0\n")
          File.chmod(0o755, path)
        end
        [ "models/ggml-large-v3-turbo-q5_0.bin",
          "models/sherpa-onnx-pyannote-segmentation-3-0/model.onnx",
          "models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx" ].each do |relative|
          File.write(File.join(root, relative), "")
        end
        false_ffmpeg = File.join(root, "bin/ffmpeg")
        File.write(false_ffmpeg, "#!/bin/sh\nexit 0\n")
        File.chmod(0o755, false_ffmpeg)

        ENV["TRANSCRIPTION_ROOT"] = root
        ENV["FFMPEG_PATH"] = false_ffmpeg
        assert_empty Transcription::Chain.missing, "la chaîne devrait être vue comme complète"
        yield
      ensure
        ENV.delete("TRANSCRIPTION_ROOT")
        ENV.delete("FFMPEG_PATH")
      end
    end
end
