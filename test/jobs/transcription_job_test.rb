require "test_helper"
require "tmpdir"

# T7 Réunions (ISC-816/825) — LE JOB, sans jamais lancer un vrai binaire.
#
# Trois choses s'y prouvent :
#   • la CONCURRENCE 1 sur une queue dédiée — une réunion de 3 h coûte 910 Mio
#     et 293 % de CPU (spike ISC-809) ; deux en parallèle, c'est la prod à
#     genoux, et une clé de concurrence CONSTANTE est ce qui l'empêche ;
#   • l'ABSENCE DE LA CHAÎNE — les binaires ne sont pas dans l'image
#     (décision d'architecture T7) : le job doit poser un état lisible, sans
#     lever, et laisser le dépôt JSON ouvert ;
#   • L'ENCHAÎNEMENT — pipeline puis pré-attribution des voix connues.
class TranscriptionJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @first_one)
    [ @first_one, @second_one ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @first_one).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @first_one, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_participants!([ @first_one.id, @second_one.id ])
    @transcript = MeetingTranscript.drop_audio!(
      entry: @entry, by: @first_one,
      fichier: Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/voice-note.webm"), "audio/webm")
    )
  end

  # ── La queue et la serrure ──────────────────────────────────────────────────

  test "le job vit sur SA queue, avec une concurrence verrouillée à 1 pour toute l'app" do
    assert_equal "transcription", TranscriptionJob.new.queue_name
    assert_equal 1, TranscriptionJob.concurrency_limit

    # La clé est CONSTANTE : deux réunions, deux hubs, la même serrure. C'est
    # ce qui garantit qu'il n'y a jamais deux transcriptions en parallèle.
    first = TranscriptionJob.new(@transcript.id).concurrency_key
    second = TranscriptionJob.new(@transcript.id + 1).concurrency_key
    assert_equal first, second
    assert first.present?
  end

  test "le dépôt d'un audio met un job en file, sur sa queue" do
    assert_enqueued_with(job: TranscriptionJob, queue: "transcription") do
      TranscriptionJob.perform_later(@transcript.id)
    end
  end

  # ── La chaîne absente n'est pas une panne ───────────────────────────────────

  test "chaîne absente : l'état devient « indisponible », nommément, sans aucune exception" do
    # Aucun stub du pipeline : c'est bien la DÉTECTION qui doit arrêter le job
    # avant tout shell-out. Les chemins par défaut n'existent pas sur cette
    # machine — exactement la situation de la prod aujourd'hui.
    assert_nothing_raised { TranscriptionJob.perform_now(@transcript.id) }

    @transcript.reload
    assert @transcript.unavailable?
    assert_equal "chain_unavailable", @transcript.error_code
    assert @transcript.error_detail.include?("whisper-cli"), "ce qui manque est NOMMÉ : #{@transcript.error_detail}"
    assert @transcript.audio.attached?, "l'enregistrement reste là — relancer suffira"
  end

  test "chaîne absente : le dépôt d'un transcript déjà fait reste ouvert (D8)" do
    TranscriptionJob.perform_now(@transcript.id)

    transcript = MeetingTranscript.drop_json!(entry: @entry, by: @first_one,
      contenu: [ { "speaker" => "Michael", "text" => "On attaque la parcelle sud." } ])
    assert transcript.ready?
    assert_equal 1, transcript.voices_total
  end

  # ── L'enchaînement, pipeline doublé ─────────────────────────────────────────

  test "chaîne présente : le pipeline tourne, puis les voix connues arrivent pré-attribuées" do
    VoicePrint.enroll!(user: @second_one, hub: @hub, embedding: [ 1.0, 0.2, 0.1, 0.0 ])

    with_channel_available do
      stub_singleton(Transcription::Pipeline, :new, pipeline_double) do
        TranscriptionJob.perform_now(@transcript.id)
      end
    end

    @transcript.reload
    assert @transcript.ready?
    assert_equal 2, @transcript.voices_total
    recognized = @transcript.speakers.find_by(label: "speaker_0")
    assert_equal @second_one.id, recognized.user_id
    assert recognized.recognized
    assert_not recognized.confirmed?, "la reconnaissance propose, elle ne confirme pas"
    assert_nil @transcript.speakers.find_by(label: "speaker_1").user_id, "l'inconnue reste à attribuer"
  end

  test "un échec du pipeline laisse un état NOMMÉ, jamais un transcript bloqué en « en cours »" do
    failure = Object.new
    def failure.call = raise Transcription::Pipeline::Failure.new(:whisper_failed, "code de sortie 1")

    with_channel_available do
      stub_singleton(Transcription::Pipeline, :new, ->(_) { failure }) do
        assert_nothing_raised { TranscriptionJob.perform_now(@transcript.id) }
      end
    end

    @transcript.reload
    assert @transcript.failed?
    assert_equal "whisper_failed", @transcript.error_code
  end

  test "un transcript disparu ne fait pas planter le worker" do
    id = @transcript.id
    @transcript.destroy!
    assert_nothing_raised { TranscriptionJob.perform_now(id) }
  end

  private

  # Le pipeline DOUBLÉ : il pose exactement ce que le vrai poserait, sans
  # toucher à un binaire. Une voix porte une empreinte proche de celle enrôlée,
  # l'autre non — de quoi prouver la pré-attribution ET sa retenue.
  def pipeline_double
    transcript = @transcript
    no = Object.new
    no.define_singleton_method(:call) do
      transcript.mark_ready!(
        lines: [ { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
                 { "speaker" => "speaker_1", "text" => "Le devis est arrivé." } ],
        embeddings: { "speaker_0" => [ 0.98, 0.25, 0.12, 0.02 ], "speaker_1" => [ 0.1, 0.9, -0.4, 0.2 ] },
        duration_seconds: 18_720, processing_seconds: 11_280
      )
    end
    ->(_) { no }
  end

  # Une chaîne PRÉSENTE, sans installer whisper ni sherpa-onnx : on pose de
  # vrais fichiers aux vrais chemins, et c'est la VRAIE détection qui les
  # trouve. Rien n'est stubé côté `Chain` — donc ce test prouve aussi que la
  # disposition documentée dans la PR est bien celle que le code cherche.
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
