require "test_helper"

# #1111 (ISC-1026) — LE RECOUSAGE des voix entre tranches, sans binaire.
#
# C'est le critère qui décide si le découpage vaut quelque chose : la même
# personne parle en tranche 1 et en tranche 4, et le transcript final doit
# compter UNE voix, pas deux. Les empreintes sont fabriquées en quatre
# dimensions, avec des cosinus calculés, pas devinés.
class TranscriptionStitchingTest < ActiveSupport::TestCase
  A  = [ 1.0, 0.0, 0.0, 0.0 ].freeze
  A2 = [ 0.99, 0.10, 0.05, 0.0 ].freeze   # la même personne, un autre quart d'heure : cos(A, A2) ≈ 0,99
  B  = [ 0.0, 1.0, 0.0, 0.0 ].freeze      # cos(A, B) = 0
  C  = [ 0.6, 0.8, 0.0, 0.0 ].freeze      # cos(A, C) = 0,6 — la zone où le seuil décide

  def tranche(index, start, voice)
    tours = []
    embeddings = {}
    t = start
    voice.each do |label, (vector, duration)|
      tours << { "start" => t, "end" => t + duration, "speaker" => label }
      embeddings[label] = vector if vector
      t += duration + 1.0
    end
    { "index" => index, "start" => start, "turns" => tours, "embeddings" => embeddings }
  end

  def recoudre(tranches, threshold: 0.55)
    Transcription::Stitching.call(slices: tranches, threshold: threshold)
  end

  test "la même voix en tranche 1 et en tranche 4 compte pour UNE voix, pas deux" do
    result = recoudre([
      tranche(0, 0.0, "speaker_0" => [ A, 30.0 ]),
      tranche(1, 900.0, "speaker_0" => [ B, 30.0 ]),
      tranche(2, 1800.0, "speaker_0" => [ B, 30.0 ]),
      tranche(3, 2700.0, "speaker_0" => [ A2, 30.0 ])
    ])

    assert_equal 2, result["embeddings"].size, "deux personnes ont parlé, pas quatre étiquettes locales"
    first = result["turns"].find { |t| t["start"] == 0.0 }["speaker"]
    last = result["turns"].find { |t| t["start"] == 2700.0 }["speaker"]
    assert_equal first, last, "A en tranche 1 et A en tranche 4 portent la même étiquette globale"
    assert_not_equal first, result["turns"].find { |t| t["start"] == 900.0 }["speaker"]
  end

  test "deux tranches dont les empreintes divergent rendent deux voix" do
    result = recoudre([ tranche(0, 0.0, "speaker_0" => [ A, 20.0 ]), tranche(1, 900.0, "speaker_0" => [ B, 20.0 ]) ])

    assert_equal 2, result["embeddings"].size
    assert_equal %w[speaker_0 speaker_1], result["turns"].map { |t| t["speaker"] }
  end

  test "une étiquette locale ne vaut JAMAIS d'une tranche à l'autre : c'est l'empreinte qui décide" do
    # `speaker_1` en tranche 0 est la voix A ; `speaker_0` en tranche 1 est aussi A.
    result = recoudre([
      tranche(0, 0.0, "speaker_0" => [ B, 10.0 ], "speaker_1" => [ A, 40.0 ]),
      tranche(1, 900.0, "speaker_0" => [ A2, 40.0 ], "speaker_1" => [ B, 10.0 ])
    ])

    assert_equal 2, result["embeddings"].size
    a_t0 = result["turns"].find { |t| t["start"] == 11.0 }["speaker"]
    a_t1 = result["turns"].find { |t| t["start"] == 900.0 }["speaker"]
    assert_equal a_t0, a_t1
  end

  test "le seuil décide : à 0,6 de cosinus, 0,55 recoud et 0,7 sépare" do
    tranches = [ tranche(0, 0.0, "speaker_0" => [ A, 20.0 ]), tranche(1, 900.0, "speaker_0" => [ C, 20.0 ]) ]

    assert_equal 1, recoudre(tranches, threshold: 0.55)["embeddings"].size
    assert_equal 2, recoudre(tranches, threshold: 0.7)["embeddings"].size
  end

  test "l'empreinte globale est la moyenne pondérée par la durée, renormalisée" do
    result = recoudre([ tranche(0, 0.0, "speaker_0" => [ A, 30.0 ]), tranche(1, 900.0, "speaker_0" => [ A2, 10.0 ]) ])

    vector = result["embeddings"]["speaker_0"]
    assert_in_delta 1.0, Math.sqrt(vector.sum { |x| x * x }), 1e-9, "normalisée"
    # (30·A + 10·A2/‖A2‖) / 40, puis renormalisé : la composante 1 domine, la 2 pèse un quart de celle de A2.
    expected = Transcription::Stitching.normaliser(A.each_with_index.map { |x, i| (x * 30 + Transcription::Stitching.normaliser(A2)[i] * 10) / 40.0 })
    expected.each_with_index { |x, i| assert_in_delta x, vector[i], 1e-9 }
  end

  test "une voix locale SANS empreinte reste orpheline, étiquetée par sa tranche" do
    result = recoudre([
      tranche(0, 0.0, "speaker_0" => [ A, 20.0 ]),
      tranche(2, 1800.0, "speaker_0" => [ A2, 20.0 ], "speaker_1" => [ nil, 0.8 ])
    ])

    assert_equal 1, result["embeddings"].size
    orphaned = result["turns"].find { |t| t["start"] == 1821.0 }
    assert_equal "speaker_1_t2", orphaned["speaker"], "unique dans le fichier, et lisible dans un relevé"
  end

  test "les tours sortent triés dans le temps, quelle que soit l'ordre des tranches" do
    result = recoudre([ tranche(1, 900.0, "speaker_0" => [ A, 5.0 ]), tranche(0, 0.0, "speaker_0" => [ A2, 5.0 ]) ])

    assert_equal [ 0.0, 900.0 ], result["turns"].map { |t| t["start"] }
  end
end
