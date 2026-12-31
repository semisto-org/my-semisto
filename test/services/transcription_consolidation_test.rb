require "test_helper"

# #1111 (ISC-1027, ISC-1028) — LE REPLI DES MIETTES et LE RATTACHEMENT DES
# FRAGMENTS, sur le relevé de la réunion du 03/09.
#
# Provenance du jeu de données — la réunion de Michael (1 h 36, trois
# personnes), diarisée en sept tranches de 900 s puis recousue, nuit du
# 03→04/09/2026 :
#
#   onze voix : speaker_0 = 46 %, speaker_1 = 31 %, speaker_2 = 22 % de la
#   parole, puis huit miettes repliées à la main sur la voix la plus proche :
#     speaker_3  (0,1 %) → speaker_2  (cos +0,37)
#     speaker_4  (0,2 %) → speaker_2  (cos +0,46)
#     speaker_5  (0,0 %) → speaker_0  (cos +0,44)
#     speaker_6  (0,1 %) → speaker_2  (cos +0,15)
#     speaker_7  (0,1 %) → speaker_2  (cos +0,37)
#     speaker_8  (0,2 %) → speaker_0  (cos +0,35)
#     speaker_9  (0,1 %) → speaker_1  (cos +0,36)
#     speaker_10 (0,1 %) → speaker_2  (cos +0,49)
#   puis « fragments sans empreinte rattachés : 101 » → 3 voix, 47 / 31 / 22 %.
#
# Les empreintes sont reconstruites en quatre dimensions de sorte que chaque
# miette ait EXACTEMENT le cosinus du relevé avec la voix qu'il nomme (et 0,1
# avec les deux autres) ; les tours suivent les parts du relevé.
class TranscriptionConsolidationTest < ActiveSupport::TestCase
  ACTUAL = { "speaker_0" => [ 1.0, 0.0, 0.0, 0.0 ], "speaker_1" => [ 0.0, 1.0, 0.0, 0.0 ], "speaker_2" => [ 0.0, 0.0, 1.0, 0.0 ] }.freeze
  # Durées par cycle : 23 / 15,5 / 11 s → 46,5 / 31,3 / 22,2 % — le relevé.
  DURATIONS = { "speaker_0" => 23.0, "speaker_1" => 15.5, "speaker_2" => 11.0 }.freeze
  CYCLES = 100
  PAUSE = 2.0
  # miette => [voix nommée par le relevé, cosinus du relevé, durée de sa parole (≈ 0,1 % de 4 950 s)]
  BREADCRUMBS = {
    "speaker_3" => [ "speaker_2", 0.37, 5.0 ],
    "speaker_4" => [ "speaker_2", 0.46, 10.0 ],
    "speaker_5" => [ "speaker_0", 0.44, 2.0 ],
    "speaker_6" => [ "speaker_2", 0.15, 5.0 ],
    "speaker_7" => [ "speaker_2", 0.37, 5.0 ],
    "speaker_8" => [ "speaker_0", 0.35, 10.0 ],
    "speaker_9" => [ "speaker_1", 0.36, 5.0 ],
    "speaker_10" => [ "speaker_2", 0.49, 5.0 ]
  }.freeze

  def breadcrumb_fingerprint(to, cosine)
    other = 0.1
    components = ACTUAL.keys.map { |r| r == to ? cosine : other }
    remainder = Math.sqrt(1.0 - components.sum { |x| x * x })
    components + [ remainder ]
  end

  # Le relevé, rejoué : 300 tours réels en cycles 0/1/2, une miette après les
  # tours 12k+1, et 101 fragments de 0,8 s SANS empreinte — un avant le tout
  # premier tour (un seul voisin possible), puis un après chaque tour multiple
  # de trois, tantôt collé au tour d'avant (0,4 s), tantôt au tour d'après
  # (0,3 s), pour que la règle du plus proche se voie.
  def statement
    tours = []
    fragments = []
    cursor = 1.0
    fragments << { "start" => 0.1, "end" => 0.9, "speaker" => "speaker_9_t0" }
    (CYCLES * 3).times do |i|
      label = "speaker_#{i % 3}"
      tours << { "start" => cursor, "end" => cursor + DURATIONS[label], "speaker" => label }
      finish = cursor + DURATIONS[label]
      if (i % 3).zero?
        k = i / 3
        start = finish + (k.even? ? 0.4 : 0.9)
        fragments << { "start" => start, "end" => start + 0.8, "speaker" => "speaker_#{4 + (k % 5)}_t#{(finish / 900).floor}" }
      end
      if i % 12 == 1 && (i / 12) < BREADCRUMBS.size
        breadcrumb, (_, _, duration) = BREADCRUMBS.to_a[i / 12]
        tours << { "start" => finish + 0.6, "end" => finish + 0.6 + duration, "speaker" => breadcrumb }
      end
      cursor = finish + PAUSE
    end
    embeddings = ACTUAL.merge(BREADCRUMBS.to_h { |m, (to, cos, _)| [ m, breadcrumb_fingerprint(to, cos) ] })
    [ tours + fragments, embeddings, fragments ]
  end

  def parts(tours)
    total = tours.sum { |t| t["end"] - t["start"] }
    tours.each_with_object(Hash.new(0.0)) { |t, h| h[t["speaker"]] += (t["end"] - t["start"]) / total }
  end

  def consolidate(tours, embeddings, negligible_share: 0.01)
    Transcription::Consolidation.call(turns: tours, embeddings: embeddings, negligible_share: negligible_share)
  end

  test "le relevé du 03/09 : onze voix rendent TROIS voix, chaque miette allant à celle que le relevé nomme" do
    tours, embeddings, _ = statement
    assert_equal 11, embeddings.size, "onze empreintes en entrée, comme dans le relevé"
    BREADCRUMBS.each { |m, (to, cos, _)| assert_in_delta cos, VoicePrint.cosine(embeddings[m], embeddings[to]), 1e-9 }

    result = consolidate(tours, embeddings)

    assert_equal %w[speaker_0 speaker_1 speaker_2], result["embeddings"].keys.sort_by { |l| l[/\d+/].to_i }
    assert_equal BREADCRUMBS.transform_values(&:first), result["folded"]
    assert_equal 3, result["turns"].map { |t| t["speaker"] }.uniq.size
  end

  test "les parts de parole après repli sont celles du relevé : 46 / 31 / 22" do
    tours, embeddings, _ = statement
    after = parts(consolidate(tours, embeddings)["turns"])

    assert_in_delta 0.465, after["speaker_0"], 0.01
    assert_in_delta 0.31, after["speaker_1"], 0.01
    assert_in_delta 0.225, after["speaker_2"], 0.01
  end

  test "les 101 fragments sans empreinte rejoignent leur voisin, et aucun ne fonde une voix" do
    tours, embeddings, fragments = statement
    assert_equal 101, fragments.size

    result = consolidate(tours, embeddings)

    assert_equal 101, result["attached"]
    assert_empty result["turns"].select { |t| t["speaker"].include?("_t") }, "plus aucune étiquette de tranche"
    assert_equal 3, result["turns"].map { |t| t["speaker"] }.uniq.size
  end

  test "un fragment va au tour réel le plus PROCHE dans le temps — avant, après, ou le seul disponible" do
    tours, embeddings, fragments = statement
    result = consolidate(tours, embeddings)
    by_start = result["turns"].index_by { |t| t["start"] }

    # Avant le tout premier tour : un seul voisin, le tour 0 (speaker_0).
    assert_equal "speaker_0", by_start[0.1]["speaker"]
    # Après le tour 0 (k = 0, pair) : collé à 0,4 s du tour d'avant (speaker_0), à 0,8 s du suivant.
    assert_equal "speaker_0", by_start[fragments[1]["start"]]["speaker"]
    # Après le tour 3 (k = 1, impair) : à 0,9 s du tour d'avant, à 0,3 s du tour 4 (speaker_1) → speaker_1.
    assert_equal "speaker_1", by_start[fragments[2]["start"]]["speaker"]
  end

  test "une voix sous la part nommée est une miette ; au-dessus, une vraie voix — et la part se surcharge" do
    tours, embeddings, _ = statement
    # À 30 %, speaker_2 (22 %) devient elle-même une miette : repliée sur la plus proche.
    assert_equal 2, consolidate(tours, embeddings, negligible_share: 0.30)["embeddings"].size
    # À 0 %, rien n'est une miette : les onze voix restent.
    assert_equal 11, consolidate(tours, embeddings, negligible_share: 0.0)["embeddings"].size
  end

  test "sans aucune empreinte, rien n'est replié ni rattaché — on rend tel quel" do
    tours = [ { "start" => 0.0, "end" => 0.5, "speaker" => "speaker_0_t0" } ]
    result = consolidate(tours, {})

    assert_equal tours, result["turns"]
    assert_equal 0, result["attached"]
  end

  test "un fichier où toute voix est sous la part nommée garde au moins la plus bavarde" do
    tours = 200.times.map { |i| { "start" => i * 2.0, "end" => i * 2.0 + 1.0, "speaker" => "speaker_#{i % 200}" } }
    embeddings = 200.times.to_h { |i| [ "speaker_#{i}", [ Math.cos(i), Math.sin(i), 0.0, 0.0 ] ] }
    tours.first["end"] = 3.0

    result = consolidate(tours, embeddings)
    assert_equal 1, result["embeddings"].size
    assert_equal [ "speaker_0" ], result["turns"].map { |t| t["speaker"] }.uniq
  end

  test "la renumérotation suit l'ordre de première prise de parole" do
    result = { "turns" => [ { "start" => 0.0, "end" => 1.0, "speaker" => "speaker_7" },
                              { "start" => 2.0, "end" => 3.0, "speaker" => "speaker_2" },
                              { "start" => 4.0, "end" => 5.0, "speaker" => "speaker_7" } ],
                 "embeddings" => { "speaker_2" => [ 0, 1 ], "speaker_7" => [ 1, 0 ] } }

    renumbered = Transcription::Consolidation.renumber(result)
    assert_equal %w[speaker_0 speaker_1 speaker_0], renumbered["turns"].map { |t| t["speaker"] }
    assert_equal({ "speaker_0" => [ 1, 0 ], "speaker_1" => [ 0, 1 ] }, renumbered["embeddings"])
  end
end
