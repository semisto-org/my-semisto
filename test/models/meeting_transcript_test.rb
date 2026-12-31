require "test_helper"

# T7 Réunions (ISC-816/824, #997) — LE TRANSCRIPT au modèle : les deux dépôts
# (D8), la forme qui fait foi (`{speaker, text}`, celle d'un vrai export
# MacWhisper), les voix qui s'en déduisent, et les refus NOMMÉS.
class MeetingTranscriptTest < ActiveSupport::TestCase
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
  end

  # La forme EXACTE d'un export MacWhisper, vérifiée sur un vrai fichier.
  def macwhisper
    [ { "speaker" => "Michael", "text" => "On attaque la parcelle sud." },
      { "speaker" => "Mohammad", "text" => "Le goutte-à-goutte revient à 2 400 € posé." },
      { "speaker" => "Michael", "text" => "D'accord, on le met dans les actions." } ]
  end

  # ── Le dépôt d'un transcript déjà fait (D8) ─────────────────────────────────

  test "un JSON plat {speaker, text} se dépose tel quel et devient un transcript prêt" do
    transcript = MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: macwhisper.to_json)

    assert transcript.ready?
    assert_equal "uploaded", transcript.source
    assert_equal 3, transcript.lines.size
    assert_equal "On attaque la parcelle sud.", transcript.lines.first["text"]
    assert_equal [ "Michael", "Mohammad" ], transcript.speakers.map(&:label)
    assert_equal 0, transcript.voices_attributed
    assert_equal 2, transcript.voices_total
  end

  test "les horodatages voyagent quand la source en a, et manquent sans mentir quand elle n'en a pas" do
    with = MeetingTranscript.parse([ { "speaker" => "A", "text" => "bonjour", "start" => 1.5, "end" => 3.0 } ])
    assert_equal 1.5, with.first["start"]

    without = MeetingTranscript.parse(macwhisper)
    assert_not without.first.key?("start")
  end

  test "un tableau enveloppé dans un objet passe aussi — les exports en font parfois autant" do
    transcript = MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: { "lines" => macwhisper }.to_json)
    assert_equal 3, transcript.lines.size
  end

  test "la VIGNETTE d'une voix est sa première réplique — c'est elle qui aide à reconnaître qui parle" do
    transcript = MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: macwhisper)
    michael = transcript.speakers.find_by(label: "Michael")

    assert_equal "On attaque la parcelle sud.", michael.excerpt
    assert_equal 0, michael.position
  end

  # ── Les refus NOMMÉS ────────────────────────────────────────────────────────

  test "ce qui n'a pas la forme {speaker, text} est refusé nommément, jamais avalé en silence" do
    [ "pas du json", "{}", [].to_json, [ { "text" => "sans locuteur" } ].to_json,
      [ { "speaker" => "A" } ].to_json, { "autre" => [] }.to_json ].each do |charge|
      assert_raises(MeetingTranscript::InvalidPayload, "accepté à tort : #{charge}") do
        MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: charge)
      end
    end
    assert_nil @entry.reload.meeting_transcript, "aucun transcript vide ne survit à un refus"
  end

  test "un dépôt n'écrase pas un pipeline en cours : refus `Processing`" do
    transcript = MeetingTranscript.create!(schedule_entry: @entry, created_by: @first_one, status: "processing")

    assert_raises(MeetingTranscript::Processing) do
      MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: macwhisper)
    end
    assert_equal "processing", transcript.reload.status
  end

  test "un transcript déposé REMPLACE le précédent — il n'y en a qu'un par réunion" do
    MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: macwhisper)
    MeetingTranscript.drop_json!(entry: @entry, by: @second_one,
                                    contenu: [ { "speaker" => "Claire", "text" => "Autre version." } ])

    assert_equal 1, MeetingTranscript.where(schedule_entry: @entry).count
    assert_equal [ "Claire" ], @entry.reload.meeting_transcript.speakers.map(&:label)
  end

  # ── Le dépôt d'audio ────────────────────────────────────────────────────────

  test "déposer un audio ouvre une fiche en attente, prête pour le job" do
    transcript = drop_audio

    assert transcript.pending?
    assert_equal "server", transcript.source
    assert transcript.audio.attached?
    assert_empty transcript.lines
  end

  test "redéposer un audio efface le travail précédent — on s'est trompé de fichier" do
    transcript = MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: macwhisper)
    assert_equal 2, transcript.voices_total

    redepose = drop_audio
    assert_equal transcript.id, redepose.id
    assert redepose.pending?
    assert_equal 0, redepose.speakers.count
  end

  # ── Les voix et leur lecture ────────────────────────────────────────────────

  test "recomposer les voix garde les attributions déjà tranchées par un humain" do
    transcript = MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: macwhisper)
    transcript.speakers.find_by(label: "Michael").assign!(@first_one.id)

    transcript.rebuild_speakers!
    assert_equal @first_one.id, transcript.speakers.find_by(label: "Michael").user_id
  end

  test "le transcript LU porte les noms attribués, et l'étiquette brute sinon" do
    transcript = MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: macwhisper)
    transcript.speakers.find_by(label: "Michael").assign!(@second_one.id)

    rows = transcript.reload.resolved_lines
    assert_equal @second_one.display_name, rows.first["speaker_name"]
    assert_equal "Mohammad", rows.second["speaker_name"], "une voix non attribuée garde son étiquette"
    assert_equal @second_one.id, rows.first["user_id"]
  end

  # #1110 (ISC-1020) — la présence DISTINGUE, elle ne RETIRE plus. La règle et
  # ses cas limites (isolation, Nova, organisateurs) vivent dans
  # `meeting_voice_candidates_test.rb` ; ce qui se joue ici, c'est que le
  # relevé de présence ne referme plus la liste sur une seule personne.
  test "les CANDIDATS sont l'UNION des présents et des invités — un seul présent n'efface pas les autres" do
    transcript = MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: macwhisper)
    assert_equal [ @first_one.id, @second_one.id ].sort, transcript.candidates.map(&:id).sort

    @entry.meeting_presences.create!(user: @second_one, last_seen_at: Time.current, attended_at: Time.current)
    assert_equal [ @first_one.id, @second_one.id ].sort, transcript.reload.candidates.map(&:id).sort,
      "un seul portable ouvert sur la table ne retire personne de la réunion"
    assert_equal [ @second_one.id ], transcript.attended_candidate_ids,
      "la présence reste une information — l'écran range les présents en tête"
  end

  test "les états du pipeline se posent, jamais ne se devinent" do
    transcript = drop_audio

    transcript.start_processing!
    assert transcript.processing?
    assert transcript.busy?

    transcript.mark_unavailable!(detail: "whisper-cli (/opt/transcription/bin/whisper-cli)")
    assert transcript.unavailable?
    assert_equal "chain_unavailable", transcript.error_code
    assert_not transcript.busy?, "une chaîne absente n'occupe pas le pipeline"

    transcript.mark_failed!(:whisper_failed, "code de sortie 1")
    assert transcript.failed?
    assert_equal "whisper_failed", transcript.error_code

    transcript.mark_ready!(lines: MeetingTranscript.parse(macwhisper), processing_seconds: 11_280,
                           duration_seconds: 18_720)
    assert transcript.ready?
    assert_nil transcript.error_code
    assert_equal 11_280, transcript.processing_seconds
    assert_equal 2, transcript.voices_total
  end

  private

  def drop_audio
    file = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/voice-note.webm"), "audio/webm")
    MeetingTranscript.drop_audio!(entry: @entry, by: @first_one, fichier: file)
  end
end
