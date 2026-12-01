require "test_helper"

# #1111 (ISC-1025) — LE PLAN DE COUPE, sans jamais lancer ffmpeg.
#
# La diarisation de 1 h 36 a demandé 9,2 Go et le noyau l'a tuée : sa mémoire
# grimpe avec le carré de la durée. Le pipeline découpe donc le WAV en
# tranches, et c'est ICI que se prouve le découpage : la durée du relevé du
# 03/09 (5 755 s), une cible de 900 s, une fenêtre de 60 s, et des silences
# posés là où il faut pour que chaque règle soit visible.
class TranscriptionSlicingTest < ActiveSupport::TestCase
  DUREE = 5755.0   # la réunion du 03/09 — sept tranches de 900 s à la main
  CIBLE = 900.0
  FENETRE = 60.0

  # Autour de chaque cible, des silences qui font parler les règles :
  #   ~900  : trois candidats, le plus LONG gagne (905–907), pas le plus proche (880–880,6)
  #   ~1806 : un seul candidat, court mais suffisant
  #   ~2702 : aucun silence dans la fenêtre → coupe sèche sur la cible
  #   ~3602 : un silence à la limite haute de la fenêtre (3660–3661)
  #   ~4560 : un silence dont le milieu tombe EXACTEMENT à cible − fenêtre
  #   ~5400 : un silence, puis un reste de 6 min qui devient la dernière tranche
  SILENCES = [
    [ 880.0, 880.6 ], [ 905.0, 907.0 ], [ 955.0, 955.7 ],
    [ 1801.2, 1801.9 ],
    [ 2600.0, 2601.0 ], [ 2800.0, 2801.0 ],
    [ 3660.0, 3661.0 ],
    [ 4499.0, 4502.0 ],
    [ 5395.0, 5396.0 ]
  ].freeze

  def plan(duration: DUREE, silences: SILENCES, target: CIBLE, window: FENETRE)
    Transcription::Slicing.plan(duration: duration, silences: silences, target: target, window: window)
  end

  test "5 755 s se découpent en sept tranches contiguës, chacune sous cible + fenêtre" do
    tranches = plan

    assert_equal 7, tranches.size, "sept tranches, comme à la main le 03/09"
    assert_equal (0..6).to_a, tranches.map { |t| t["index"] }
    assert_equal 0.0, tranches.first["start"]
    assert_equal DUREE, tranches.last["end"]
    tranches.each_cons(2) { |a, b| assert_equal a["end"], b["start"], "aucun trou ni recouvrement" }
    tranches.each do |t|
      assert t["end"] - t["start"] <= CIBLE + FENETRE, "tranche #{t['index']} hors borne : #{t['end'] - t['start']} s"
    end
  end

  test "chaque coupe tombe au MILIEU d'un silence — le plus long de la fenêtre, jamais un mot" do
    coupes = plan.map { |t| t["end"] }[0..-2]

    assert_equal 906.0, coupes[0], "le silence de deux secondes (905–907) bat celui de 0,6 s pourtant plus proche"
    assert_in_delta 1801.55, coupes[1], 0.001
    assert_equal 3660.5, coupes[3], "un silence à la limite de la fenêtre compte"
    assert_equal 4500.5, coupes[4], "le milieu tombe exactement à cible − fenêtre : inclus"
    assert_equal 5395.5, coupes[5]
  end

  test "sans silence dans la fenêtre, la coupe tombe sur la cible plutôt que hors borne" do
    coupes = plan.map { |t| t["end"] }
    # 1801,55 + 900 = 2701,55 ; les silences les plus proches sont à 2600 et 2800, hors fenêtre.
    assert_in_delta 2701.55, coupes[2], 0.001
  end

  test "le reste après la dernière coupe devient la dernière tranche telle quelle" do
    derniere = plan.last
    assert_equal 5395.5, derniere["start"]
    assert_in_delta 359.5, derniere["end"] - derniere["start"], 0.001, "six minutes de queue, pas une tranche de plus"
  end

  test "un fichier plus court que cible + fenêtre fait UNE tranche, du début à la fin" do
    tranches = plan(duration: 950.0)
    assert_equal [ { "index" => 0, "start" => 0.0, "end" => 950.0 } ], tranches

    assert_equal 1, plan(duration: 45.0, silences: []).size
  end

  test "une fenêtre plus large que la moitié de la cible est bornée, et le plan reste contigu" do
    tranches = plan(duration: 3000.0, silences: [], target: 900.0, window: 5000.0)
    assert_equal 0.0, tranches.first["start"]
    assert_equal 3000.0, tranches.last["end"]
    tranches.each { |t| assert t["end"] - t["start"] <= 900.0 + 450.0 }
  end

  test "une durée de tranche nulle est refusée, nommément" do
    assert_raises(ArgumentError) { plan(target: 0) }
  end

  test "la sortie de ffmpeg silencedetect se lit telle quelle, et un silence sans fin est ignoré" do
    # Relevé réel sur un dialogue à trois voix, 2026-09-05.
    stderr = <<~ERR
      [silencedetect @ 0xcb2c3c420] silence_start: 21.425625
      [silencedetect @ 0xcb2c3c420] silence_end: 23.103375 | silence_duration: 1.67775
      [silencedetect @ 0xcb2c3c420] silence_start: 23.629625
      [silencedetect @ 0xcb2c3c420] silence_end: 24.333625 | silence_duration: 0.704
      size=N/A time=00:00:40.00 bitrate=N/A speed= 671x
      [silencedetect @ 0xcb2c3c420] silence_start: 39.2
    ERR

    assert_equal [ [ 21.425625, 23.103375 ], [ 23.629625, 24.333625 ] ], Transcription::Slicing.silences_from(stderr)
    assert_equal [], Transcription::Slicing.silences_from("")
  end
end
