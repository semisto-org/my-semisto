require "test_helper"
require "tmpdir"

# #1111 (ISC-1025, ISC-1029) — LE PIPELINE PAR TRANCHES, sans jamais lancer un
# vrai binaire.
#
# Les trois binaires sont DOUBLÉS par des scripts shell qui tiennent un journal
# de leurs appels : c'est ce journal qui prouve que whisper et la diarisation
# ne voient jamais autre chose qu'UNE tranche, et qu'une relance ne recalcule
# pas l'acquis. Le WAV est un vrai fichier (en-tête RIFF lu par le pipeline),
# de 45 s, découpé en tranches de 10 s (± 2 s) calées sur des silences que le
# faux ffmpeg « relève » toutes les dix secondes.
class TranscriptionPipelineTest < ActiveSupport::TestCase
  setup do
    @un = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @un)
    @project.project_memberships.create!(user: @un)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @un).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @un, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago), title: "Semisto Day — automne")
    @entry = @recording.recordable
    @transcript = MeetingTranscript.deposer_audio!(entry: @entry, by: @un, fichier: audio)
  end

  def audio
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/voice-note.webm"), "audio/webm")
  end

  test "un long audio se traite par tranches : plan calé sur les silences, une tranche à la fois, chacune persistée" do
    avec_chaine_doublee do |journal|
      Transcription::Pipeline.new(@transcript).call
      @transcript.reload

      assert @transcript.ready?
      assert_equal [ 0.0, 10.0, 20.0, 30.0, 40.0 ], @transcript.slice_plan.map { |t| t["start"] }, "les coupes tombent sur les silences"
      assert_equal 45.0, @transcript.slice_plan.last["end"]
      assert_equal 45, @transcript.duration_seconds

      appels = File.readlines(journal, chomp: true)
      whisper = appels.grep(/^whisper /)
      python = appels.grep(/^python /)
      assert_equal 5, whisper.size, "une invocation de whisper par tranche"
      assert_equal 5, python.size, "une diarisation par tranche"
      assert (whisper + python).all? { |l| l.include?("tranche-") }, "jamais le fichier entier : #{(whisper + python).reject { |l| l.include?('tranche-') }}"
      assert_equal 5, appels.grep(/^ffmpeg .* -ss /).size, "une extraction par tranche"

      # Les tranches sont ACQUISES, aux temps absolus.
      assert_equal 5, @transcript.slices_done_count
      deuxieme = @transcript.slices["2"]
      assert_in_delta 20.5, deuxieme["turns"].first["start"], 1e-6
      assert_in_delta 21.0, deuxieme["segments"].first["start"], 1e-6
      assert_equal({ "speaker_0" => [ 1, 0, 0, 0 ] }, deuxieme["embeddings"])

      # Recousu, consolidé, renuméroté : la tranche 1 est une autre voix, les
      # tranches 0, 2, 3 et 4 sont la même — deux voix, trois répliques.
      assert_equal %w[speaker_0 speaker_1 speaker_0], @transcript.lines.map { |l| l["speaker"] }
      assert_equal "tranche 2 tranche 3 tranche 4", @transcript.lines.last["text"]
      assert_equal 2, @transcript.voices_total
      assert_operator @transcript.processing_seconds, :>=, @transcript.slices_seconds
    end
  end

  test "un job relancé reprend à la première tranche manquante, sans recalculer l'acquis (ISC-1029)" do
    avec_chaine_doublee(fail_at: 3) do |journal|
      erreur = assert_raises(Transcription::Pipeline::Failure) { Transcription::Pipeline.new(@transcript).call }
      assert_equal "whisper_failed", erreur.code
      @transcript.reload
      assert @transcript.processing?, "l'état est au job ; le pipeline laisse l'acquis"
      assert_equal 3, @transcript.slices_done_count, "les tranches 0, 1 et 2 sont acquises"
      assert_equal 4, File.readlines(journal).grep(/^whisper /).size, "la 4e invocation a échoué"
      acquis = @transcript.slices_seconds

      File.write(journal, "")
      ENV.delete("TRANSCRIPTION_FAIL_AT")
      Transcription::Pipeline.new(@transcript).call
      @transcript.reload

      assert @transcript.ready?
      appels = File.readlines(journal, chomp: true)
      assert_equal [ "tranche-3.wav", "tranche-4.wav" ], appels.grep(/^whisper /).map { |l| l[/tranche-\d\.wav/] }, "rien d'acquis n'est recalculé"
      assert_equal 2, appels.grep(/^python /).size
      assert_empty appels.grep(/silencedetect/), "le plan de coupe est persisté, pas recalculé"
      assert_equal 5, @transcript.slices_done_count
      assert_operator @transcript.processing_seconds, :>=, acquis, "le compteur additionne les deux runs"
      assert_equal %w[speaker_0 speaker_1 speaker_0], @transcript.lines.map { |l| l["speaker"] }
    end
  end

  test "un nouvel audio déposé remet le travail par tranches à zéro" do
    @transcript.plan_slices!([ { "index" => 0, "start" => 0.0, "end" => 10.0 } ], duration_seconds: 10)
    @transcript.slice_done!(0, segments: [], turns: [], embeddings: {}, seconds: 3)
    assert_equal 1, @transcript.reload.slices_done_count
    @transcript.update!(status: "failed")

    MeetingTranscript.deposer_audio!(entry: @entry, by: @un, fichier: audio)

    assert_equal({}, @transcript.reload.work)
    assert_nil @transcript.duration_seconds
  end

  private

  # La chaîne DOUBLÉE : de vrais fichiers aux vrais chemins, et trois scripts
  # qui journalisent leurs appels. `fail_at:` fait échouer whisper sur cette
  # tranche-là — la panne qu'un redéploiement produit au milieu du travail.
  def avec_chaine_doublee(fail_at: nil)
    Dir.mktmpdir("chaine") do |racine|
      FileUtils.mkdir_p(File.join(racine, "bin"))
      FileUtils.mkdir_p(File.join(racine, "venv/bin"))
      FileUtils.mkdir_p(File.join(racine, "models/sherpa-onnx-pyannote-segmentation-3-0"))
      journal = File.join(racine, "journal")
      File.write(journal, "")
      wav = File.join(racine, "source.wav")
      File.binwrite(wav, wav_de(45))

      poser(File.join(racine, "bin/ffmpeg"), FAUX_FFMPEG)
      poser(File.join(racine, "bin/whisper-cli"), FAUX_WHISPER)
      poser(File.join(racine, "venv/bin/python"), FAUX_PYTHON)

      ENV["TRANSCRIPTION_ROOT"] = racine
      ENV["FFMPEG_PATH"] = File.join(racine, "bin/ffmpeg")
      ENV["TRANSCRIPTION_JOURNAL"] = journal
      ENV["TRANSCRIPTION_WAV"] = wav
      ENV["TRANSCRIPTION_FAIL_AT"] = fail_at.to_s if fail_at
      ENV["DIARIZATION_SLICE_SECONDS"] = "10"
      ENV["DIARIZATION_SLICE_WINDOW_SECONDS"] = "2"
      yield journal
    ensure
      %w[TRANSCRIPTION_ROOT FFMPEG_PATH TRANSCRIPTION_JOURNAL TRANSCRIPTION_WAV TRANSCRIPTION_FAIL_AT
         DIARIZATION_SLICE_SECONDS DIARIZATION_SLICE_WINDOW_SECONDS].each { |v| ENV.delete(v) }
    end
  end

  def poser(chemin, contenu)
    File.write(chemin, contenu)
    File.chmod(0o755, chemin)
  end

  # Un VRAI WAV PCM 16 bits mono 16 kHz de `secondes` de silence — l'en-tête
  # que le pipeline lit pour connaître la durée.
  def wav_de(secondes)
    donnees = secondes * 16_000 * 2
    "RIFF" + [ 36 + donnees ].pack("V") + "WAVE" +
      "fmt " + [ 16 ].pack("V") + [ 1, 1, 16_000, 32_000, 2, 16 ].pack("vvVVvv") +
      "data" + [ donnees ].pack("V") + ("\0" * donnees)
  end

  # ffmpeg : la conversion et l'extraction COPIENT le WAV source ; le relevé de
  # silences en « trouve » un toutes les dix secondes (9,7–10,3, 19,7–20,3…).
  FAUX_FFMPEG = <<~'SH'
    #!/bin/sh
    echo "ffmpeg $*" >> "$TRANSCRIPTION_JOURNAL"
    case " $* " in
      *silencedetect*)
        for s in 9 19 29 39; do
          echo "[silencedetect @ 0x0] silence_start: $s.7" >&2
          echo "[silencedetect @ 0x0] silence_end: $((s+1)).3 | silence_duration: 0.6" >&2
        done ;;
      *)
        for last; do :; done
        cp "$TRANSCRIPTION_WAV" "$last" ;;
    esac
    exit 0
  SH

  # whisper-cli : un segment par tranche, dont le texte nomme la tranche ;
  # échoue sur la tranche `TRANSCRIPTION_FAIL_AT`.
  FAUX_WHISPER = <<~'SH'
    #!/bin/sh
    echo "whisper $*" >> "$TRANSCRIPTION_JOURNAL"
    wav=""; prefix=""
    while [ $# -gt 0 ]; do
      case "$1" in -f) wav="$2"; shift ;; -of) prefix="$2"; shift ;; esac
      shift
    done
    n=$(basename "$wav" .wav | sed 's/tranche-//')
    if [ -n "$TRANSCRIPTION_FAIL_AT" ] && [ "$n" = "$TRANSCRIPTION_FAIL_AT" ]; then
      echo "boum sur la tranche $n" >&2
      exit 1
    fi
    printf '{"transcription":[{"offsets":{"from":1000,"to":4000},"text":" tranche %s"}]}' "$n" > "$prefix.json"
    exit 0
  SH

  # diarize.py : un tour par tranche, la voix A partout sauf en tranche 1 (B).
  FAUX_PYTHON = <<~'SH'
    #!/bin/sh
    echo "python $*" >> "$TRANSCRIPTION_JOURNAL"
    wav=""
    while [ $# -gt 0 ]; do
      case "$1" in --wav) wav="$2"; shift ;; esac
      shift
    done
    n=$(basename "$wav" .wav | sed 's/tranche-//')
    if [ "$n" = "1" ]; then v='[0,1,0,0]'; else v='[1,0,0,0]'; fi
    printf '{"duration":10.0,"turns":[{"start":0.5,"end":4.5,"speaker":"speaker_0"}],"embeddings":{"speaker_0":%s}}' "$v"
    exit 0
  SH
end
