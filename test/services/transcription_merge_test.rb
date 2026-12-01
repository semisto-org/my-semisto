require "test_helper"

# T7 Réunions (ISC-816) — LA FUSION, sans jamais lancer un binaire.
#
# C'est le seul endroit du pipeline où il y a de la pensée : Whisper dit ce qui
# est dit et quand, la diarisation dit qui parle et quand, et personne ne les
# aligne à notre place. Le reste (ffmpeg, whisper-cli, sherpa-onnx) est du
# shell-out qu'on ne rejoue pas en test — ici on prouve l'assemblage sur des
# données mesurées à la forme exacte de ce que les deux outils produisent.
class TranscriptionMergeTest < ActiveSupport::TestCase
  # Le dialogue du spike, ramené à quatre segments : deux voix, alternées.
  SEGMENTS = [
    { "start" => 0.0,  "end" => 6.2,  "text" => " On attaque la parcelle sud." },
    { "start" => 6.2,  "end" => 12.0, "text" => " Mohammad, tu nous refais le point ?" },
    { "start" => 12.5, "end" => 20.0, "text" => " Le goutte-à-goutte revient à 2 400 € posé." },
    { "start" => 20.4, "end" => 26.0, "text" => " J'attends le second chiffrage." }
  ].freeze

  TOURS = [
    { "start" => 0.0,  "end" => 12.2, "speaker" => "speaker_0" },
    { "start" => 12.3, "end" => 26.4, "speaker" => "speaker_1" }
  ].freeze

  test "chaque segment va au tour qui le recouvre le plus, et les répliques d'une même voix se recollent" do
    lignes = Transcription::Merge.call(segments: SEGMENTS, turns: TOURS)

    assert_equal 2, lignes.size, "deux prises de parole, pas quatre segments"
    assert_equal "speaker_0", lignes.first["speaker"]
    assert_equal "On attaque la parcelle sud. Mohammad, tu nous refais le point ?", lignes.first["text"]
    assert_equal "speaker_1", lignes.second["speaker"]
    assert_equal "Le goutte-à-goutte revient à 2 400 € posé. J'attends le second chiffrage.", lignes.second["text"]
    # Les bornes de la réplique recollée vont du premier au dernier segment.
    assert_equal 0.0, lignes.first["start"]
    assert_equal 12.0, lignes.first["end"]
  end

  test "un segment à cheval revient au tour qui le recouvre le PLUS, pas au premier venu" do
    segments = [ { "start" => 10.0, "end" => 14.0, "text" => "à cheval" } ]
    tours = [ { "start" => 0.0, "end" => 11.0, "speaker" => "A" },
              { "start" => 11.0, "end" => 30.0, "speaker" => "B" } ]

    assert_equal "B", Transcription::Merge.call(segments: segments, turns: tours).first["speaker"]
  end

  test "un segment qui ne recouvre AUCUN tour va au tour le plus proche — jamais à un locuteur inconnu" do
    segments = [ { "start" => 40.0, "end" => 41.0, "text" => "un rire hors tour" } ]
    tours = [ { "start" => 0.0, "end" => 10.0, "speaker" => "A" },
              { "start" => 38.0, "end" => 39.0, "speaker" => "B" } ]

    ligne = Transcription::Merge.call(segments: segments, turns: tours).first
    assert_equal "B", ligne["speaker"]
    assert_equal "un rire hors tour", ligne["text"]
  end

  test "sans aucun tour de parole, tout revient à une voix unique — un transcript sans locuteur ne s'attribue pas" do
    lignes = Transcription::Merge.call(segments: SEGMENTS, turns: [])

    assert_equal 1, lignes.size
    assert_equal Transcription::Merge::SOLO_LABEL, lignes.first["speaker"]
    assert lignes.first["text"].start_with?("On attaque la parcelle sud.")
  end

  test "les segments vides de Whisper (silences, musique) ne produisent pas de réplique" do
    segments = [ { "start" => 0.0, "end" => 2.0, "text" => "   " },
                 { "start" => 2.0, "end" => 4.0, "text" => "[Musique]" } ]
    tours = [ { "start" => 0.0, "end" => 4.0, "speaker" => "A" } ]

    lignes = Transcription::Merge.call(segments: segments, turns: tours)
    assert_equal 1, lignes.size
    assert_equal "[Musique]", lignes.first["text"]
  end
end
