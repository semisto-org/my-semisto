require "test_helper"

# T7 Réunions (ISC-825/D16) — L'EMPREINTE VOCALE au modèle. Deux choses s'y
# prouvent, et la seconde est la plus importante :
#   • le MÉCANISME — cosinus, seuil, enrichissement par la correction humaine ;
#   • L'ÉTANCHÉITÉ — une empreinte enrôlée dans un hub ne reconnaît JAMAIS
#     personne dans un autre. C'est de la biométrie, et c'est la décision D16 de
#     Michael : elle se prouve, elle ne se commente pas.
class VoicePrintTest < ActiveSupport::TestCase
  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
  end

  # Deux vecteurs proches (même voix) et un troisième franchement ailleurs —
  # les ordres de grandeur du spike : 0,978 même locuteur, 0,31 inter-locuteurs.
  def voice_a1 = [ 1.0, 0.2, 0.1, 0.0 ]
  def voice_a2 = [ 0.98, 0.25, 0.12, 0.02 ]
  def voice_b  = [ 0.1, 0.9, -0.4, 0.2 ]

  # ── Le mécanisme ────────────────────────────────────────────────────────────

  test "le cosinus sépare la même voix des autres, avec la marge mesurée au spike" do
    same = VoicePrint.cosine(voice_a1, voice_a2)
    other = VoicePrint.cosine(voice_a1, voice_b)

    assert same > 0.95, "même voix attendue très proche, mesuré #{same}"
    assert other < 0.5, "voix différente attendue lointaine, mesuré #{other}"
    assert (same - other) > 0.2, "marge insuffisante — le mécanisme D16 ne tient pas"
  end

  test "l'incomparable vaut 0, jamais une exception : une empreinte muette n'est pas une panne" do
    assert_equal 0.0, VoicePrint.cosine([], voice_a1)
    assert_equal 0.0, VoicePrint.cosine([ 1.0, 2.0 ], voice_a1)
    assert_equal 0.0, VoicePrint.cosine([ 0.0, 0.0, 0.0, 0.0 ], voice_a1)
  end

  test "l'enrôlement crée l'empreinte, puis l'ENRICHIT — elle converge, elle ne se remplace pas" do
    print = VoicePrint.enroll!(user: @first_one, hub: @wallonie, embedding: voice_a1)
    assert_equal 1, print.samples_count
    assert_equal 4, print.dimensions
    assert_in_delta 1.0, Math.sqrt(print.embedding.sum { |v| v * v }), 0.001, "l'empreinte est normalisée"

    VoicePrint.enroll!(user: @first_one, hub: @wallonie, embedding: voice_a2)
    print.reload
    assert_equal 2, print.samples_count, "un seul enregistrement par (personne × hub)"
    assert_equal 1, VoicePrint.where(user: @first_one, hub: @wallonie).count
    assert VoicePrint.cosine(print.embedding, voice_a1) > 0.95, "la moyenne reste la même voix"
  end

  test "la reconnaissance rend la meilleure empreinte au-dessus du seuil, et rien en dessous" do
    VoicePrint.enroll!(user: @first_one, hub: @wallonie, embedding: voice_a1)
    VoicePrint.enroll!(user: @second_one, hub: @wallonie, embedding: voice_b)

    person, score = VoicePrint.recognize(voice_a2, hub: @wallonie)
    assert_equal @first_one, person
    assert score > VoicePrint.threshold

    assert_nil VoicePrint.recognize([ -1.0, 0.0, 0.0, 0.0 ], hub: @wallonie),
      "une voix qui ne ressemble à personne ne se pré-attribue pas"
  end

  test "`among` borne les candidats : on ne reconnaît pas quelqu'un qui n'était pas là" do
    VoicePrint.enroll!(user: @first_one, hub: @wallonie, embedding: voice_a1)

    assert_nil VoicePrint.recognize(voice_a2, hub: @wallonie, among: [ @second_one.id ])
    assert_equal @first_one, VoicePrint.recognize(voice_a2, hub: @wallonie, among: [ @first_one.id, @second_one.id ])&.first
  end

  test "le seuil se règle par l'environnement — le 0,55 du spike est un point de départ" do
    assert_equal VoicePrint::DEFAULT_THRESHOLD, VoicePrint.threshold

    ENV["VOICE_PRINT_THRESHOLD"] = "0.99"
    VoicePrint.enroll!(user: @first_one, hub: @wallonie, embedding: voice_a1)
    assert_nil VoicePrint.recognize(voice_b, hub: @wallonie)
    assert_equal 0.99, VoicePrint.threshold
  ensure
    ENV.delete("VOICE_PRINT_THRESHOLD")
  end

  # ── L'ÉTANCHÉITÉ (D16) — le test qui compte ────────────────────────────────

  test "une empreinte enrôlée dans un hub ne reconnaît JAMAIS personne dans un autre" do
    VoicePrint.enroll!(user: @first_one, hub: @wallonie, embedding: voice_a1)

    assert_nil VoicePrint.recognize(voice_a2, hub: @catalunya),
      "la biométrie est scellée au hub (D16) — elle ne voyage pas d'un tenant à l'autre"
    assert_equal @first_one, VoicePrint.recognize(voice_a2, hub: @wallonie)&.first
  end

  test "la même personne a deux empreintes indépendantes dans deux hubs" do
    VoicePrint.enroll!(user: @first_one, hub: @wallonie, embedding: voice_a1)
    VoicePrint.enroll!(user: @first_one, hub: @catalunya, embedding: voice_b)

    assert_equal 2, VoicePrint.where(user: @first_one).count
    assert_equal @first_one, VoicePrint.recognize(voice_b, hub: @catalunya)&.first
    assert_nil VoicePrint.recognize(voice_b, hub: @wallonie), "l'empreinte catalane ne déteint pas sur la wallonne"
  end

  test "un changement d'encodeur repart de zéro plutôt que de mélanger deux espaces" do
    print = VoicePrint.enroll!(user: @first_one, hub: @wallonie, embedding: voice_a1)
    VoicePrint.enroll!(user: @first_one, hub: @wallonie, embedding: [ 0.1, 0.2 ])

    print.reload
    assert_equal 2, print.dimensions
    assert_equal 1, print.samples_count, "le compteur repart : l'ancienne moyenne ne veut plus rien dire"
  end
end
