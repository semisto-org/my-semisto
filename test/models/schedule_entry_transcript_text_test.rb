require "test_helper"

# T7/T8 Réunions (#1057) — LE PONT entre le transcript et la matière du compte
# rendu. Il a manqué sans que rien ne s'allume : `MeetingMaterial` appelait
# `entry.try(:transcript_text)` sur une méthode qui n'existait pas, et Nova a
# rédigé « aucune transcription disponible » au-dessus de 854 répliques prêtes.
# Ce banc tient la méthode par ses deux bouts — ce qu'elle rend, et ce qu'elle
# refuse de rendre.
class ScheduleEntryTranscriptTextTest < ActiveSupport::TestCase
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

  def macwhisper
    [ { "speaker" => "SPEAKER_00", "text" => "On attaque la parcelle sud." },
      { "speaker" => "SPEAKER_01", "text" => "Le goutte-à-goutte revient à 2 400 € posé." },
      { "speaker" => "SPEAKER_00", "text" => "D'accord, on le met dans les actions." } ]
  end

  def deposer(rows = macwhisper) = MeetingTranscript.drop_json!(entry: @entry, by: @first_one, contenu: rows)

  # ── Ce que la méthode rend ──────────────────────────────────────────────────

  test "sans transcript, aucune matière n'est inventée" do
    assert_nil @entry.transcript_text
  end

  test "un transcript prêt rend une réplique par ligne, au format « Nom : texte »" do
    deposer

    text = @entry.reload.transcript_text
    assert_equal <<~ATTENDU.strip, text
      SPEAKER_00 : On attaque la parcelle sud.
      SPEAKER_01 : Le goutte-à-goutte revient à 2 400 € posé.
      SPEAKER_00 : D'accord, on le met dans les actions.
    ATTENDU
  end

  test "une voix attribuée porte le nom de la personne, une voix libre garde son étiquette brute" do
    transcript = deposer
    transcript.speakers.find_by(label: "SPEAKER_00").assign!(@second_one.id)

    text = @entry.reload.transcript_text
    assert_includes text, "#{@second_one.display_name} : On attaque la parcelle sud."
    assert_includes text, "SPEAKER_01 : Le goutte-à-goutte revient à 2 400 € posé."
    refute_includes text, "SPEAKER_00", "la voix attribuée ne garde plus son étiquette"
  end

  # ── Ce qu'elle refuse de rendre ─────────────────────────────────────────────
  #
  # Les quatre états non-`ready`, chacun avec des LIGNES en base : c'est le cas
  # dangereux. Un transcript vide se tairait tout seul ; un transcript à moitié
  # rempli, lui, donnerait à Nova une réunion tronquée qu'elle croirait entière.

  %w[pending processing failed unavailable].each do |state|
    test "un transcript `#{state}` ne donne aucune matière, même s'il porte déjà des lignes" do
      transcript = deposer
      transcript.update!(status: state)

      assert_nil @entry.reload.transcript_text,
        "un transcript #{state} n'a pas de lignes utilisables, et une matière à moitié remplie ment"
      assert_not MeetingMaterial.new(@entry).transcript?
    end
  end

  # ── Le garde-fou de longueur ────────────────────────────────────────────────

  test "au-delà de 200 000 caractères, la coupe est AU MILIEU : le déroulé et les décisions survivent" do
    resumption = "Le goutte-à-goutte de la parcelle sud revient à 2 400 € posé, hors raccordement. " * 2
    rows = [ { "speaker" => "Michael", "text" => "PREMIÈRE réplique de la réunion." } ]
    1_500.times { rows << { "speaker" => "Michael", "text" => resumption } }
    rows << { "speaker" => "Michael", "text" => "DERNIÈRE réplique de la réunion." }
    deposer(rows)

    text = @entry.reload.transcript_text
    assert_operator text.length, :<=,
      MeetingTranscript::MAX_TEXT_LENGTH + MeetingTranscript::TRUNCATION_MARKER.length + 2
    assert_includes text, MeetingTranscript::TRUNCATION_MARKER
    assert text.start_with?("Michael : PREMIÈRE réplique de la réunion."),
      "le début de la réunion — le déroulé — est gardé"
    assert text.end_with?("Michael : DERNIÈRE réplique de la réunion."),
      "la fin de la réunion — les décisions et les engagements — est gardée"
  end

  test "en deçà du seuil, rien n'est coupé ni marqué" do
    deposer

    refute_includes @entry.reload.transcript_text, MeetingTranscript::TRUNCATION_MARKER
  end
end
