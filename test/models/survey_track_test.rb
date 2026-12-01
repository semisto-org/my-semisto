require "test_helper"

# #752 — la marche du designer, du point GPS brut au trait de la scène : le tri
# des points bruyants, la découpe des trous, Douglas-Peucker, et le refus net
# de ce qui n'est pas un arpentage.
class SurveyTrackTest < ActiveSupport::TestCase
  LAT = 50.3283
  LON = 4.8813
  WIDTH_M = 400.0
  HEIGHT_M = 225.0

  setup do
    @anchor_x, @anchor_y = Lambert72.from_wgs84(lat: LAT, lon: LON)
    @concept = Concept.new(width_m: WIDTH_M, height_m: HEIGHT_M,
                           geo: { "anchor" => { "x" => @anchor_x, "y" => @anchor_y },
                                  "grid" => [ [ 100.0, 101.0 ], [ 102.0, 103.0 ] ] })
  end

  # Un point à `dx` mètres à l'est et `dy` au nord de l'ancrage, rendu en WGS84
  # — c'est ainsi qu'on écrit une marche connue au mètre près.
  def fix(dx, dy, accuracy: 5.0, at: nil)
    lat, lon = GeoAffine.wgs84_of(@anchor_x + dx, @anchor_y + dy)
    { "lat" => lat, "lon" => lon, "accuracy" => accuracy, "at" => at }.compact
  end

  # Une ligne droite est-ouest, un point par mètre, une seconde par point.
  def straight_walk(metres, from: 0, accuracy: 5.0)
    (0...metres).map { |i| fix(from + i, 0, accuracy: accuracy, at: (1_757_000_000 + i) * 1000) }
  end

  test "a straight walk becomes one stroke, simplified to its two ends" do
    track = SurveyTrack.build(concept: @concept, points: straight_walk(40))

    assert_equal 1, track.strokes.size
    assert_equal 40, track.kept
    assert_equal 0, track.dropped
    stroke = track.strokes.first
    assert_equal "pen", stroke["tool"]
    assert_equal SurveyTrack::INK, stroke["color"]
    assert_equal 2, stroke["points"].size,
                 "Douglas-Peucker à 1 m ne garde que les extrémités d'une droite"
    assert_in_delta 39.0, track.length_m, 0.5
  end

  # LE BANC DE LA SIMPLIFICATION : un détour d'un demi-mètre est du tremblement
  # de GPS et disparaît ; un détour de dix mètres est un vrai coude du chemin et
  # reste. La tolérance n'est pas un réglage cosmétique, elle décide ça.
  test "Douglas-Peucker keeps the real bends and drops the GPS jitter" do
    jitter = (0...40).map { |i| fix(i, i.even? ? 0.4 : -0.4, at: (1_757_000_000 + i) * 1000) }
    assert_equal 2, SurveyTrack.build(concept: @concept, points: jitter).strokes.first["points"].size

    bend = (0...20).map { |i| fix(i, 0, at: (1_757_000_000 + i) * 1000) } +
           (0...20).map { |i| fix(19, i, at: (1_757_000_020 + i) * 1000) }
    corner = SurveyTrack.build(concept: @concept, points: bend).strokes.first["points"]
    assert_equal 3, corner.size, "un coude franc garde son sommet"
  end

  test "the algorithm itself: a tolerance keeps what sticks out of the chord" do
    run = [ [ 0.0, 0.0, 0 ], [ 1.0, 0.2, 1 ], [ 2.0, 5.0, 2 ], [ 3.0, 0.2, 3 ], [ 4.0, 0.0, 4 ] ]

    assert_equal 3, SurveyTrack.simplify(run, 1.0).size, "le pic de 5 m survit à 1 m de tolérance"
    assert_equal 2, SurveyTrack.simplify(run, 10.0).size, "à 10 m de tolérance, plus rien ne dépasse"
    assert_equal run, SurveyTrack.simplify(run, 0.0)
  end

  test "fixes the GPS itself calls uncertain are dropped, and counted" do
    points = straight_walk(30)
    points[5]["accuracy"] = 80.0
    points[6]["accuracy"] = 45.0

    track = SurveyTrack.build(concept: @concept, points: points)

    assert_equal 28, track.kept
    assert_equal 2, track.dropped
  end

  test "a survey shorter than ten valid fixes creates nothing at all" do
    assert_nil SurveyTrack.build(concept: @concept, points: [])
    assert_nil SurveyTrack.build(concept: @concept, points: straight_walk(9))
    # Neuf bons points et vingt mauvais : c'est toujours neuf points.
    noisy = straight_walk(9) + straight_walk(20, from: 100, accuracy: 90.0)
    assert_nil SurveyTrack.build(concept: @concept, points: noisy)

    assert_not_nil SurveyTrack.build(concept: @concept, points: straight_walk(10))
  end

  # LE TROU DE SAFARI. L'app passe en arrière-plan trois minutes ; au retour, le
  # point suivant est à cent mètres. Relier les deux tracerait une ligne droite
  # à travers le jardin — un trait FAUX. On coupe : le trou se voit.
  test "a gap in time cuts the track in two rather than drawing a line through the garden" do
    before = straight_walk(15)
    after = (0...15).map { |i| fix(120 + i, 0, at: (1_757_000_200 + i) * 1000) }

    track = SurveyTrack.build(concept: @concept, points: before + after)

    assert_equal 2, track.strokes.size, "deux traits, et le trou entre eux"
    assert_equal 30, track.kept
  end

  test "a teleport without a time gap is cut too" do
    walk = straight_walk(12) + (0...12).map { |i| fix(150 + i, 0, at: (1_757_000_012 + i) * 1000) }

    assert_equal 2, SurveyTrack.build(concept: @concept, points: walk).strokes.size
  end

  test "walking out of the plan cuts the stroke and comes back on its own" do
    inside = straight_walk(12, from: -150)
    outside = (0...12).map { |i| fix(-400 - i, 0, at: (1_757_000_100 + i) * 1000) }
    back = (0...12).map { |i| fix(-150 + i, 0, at: (1_757_000_200 + i) * 1000) }

    track = SurveyTrack.build(concept: @concept, points: inside + outside + back)

    assert_equal 2, track.strokes.size, "ce qui sort du plan ne s'y dessine pas"
    track.strokes.each do |stroke|
      stroke["points"].each do |x, y, _p|
        assert x.between?(0, 1) && y.between?(0, 1), "un point hors scène a été gardé : #{[ x, y ].inspect}"
      end
    end
  end

  test "points outside Wallonia are refused — a GPS there is not this terrain" do
    paris = 12.times.map { |i| { "lat" => 48.8566, "lon" => 2.3522 + i * 0.0001, "accuracy" => 4.0 } }

    assert_nil SurveyTrack.build(concept: @concept, points: paris)
  end

  test "a stroke passes the SketchLayer validations without a single tweak" do
    track = SurveyTrack.build(concept: @concept, points: straight_walk(30))
    layer = SketchLayer.new(name: "Arpentage", kind: "track", strokes: track.strokes)

    assert layer.valid?, layer.errors.full_messages.join(", ")
    assert layer.track?
  end

  test "junk in the payload never reaches the geometry" do
    junk = [ nil, "pas un point", { "lat" => "nord", "lon" => 4.88 }, { "lon" => 4.88 } ]

    assert_nil SurveyTrack.build(concept: @concept, points: junk)
    assert_equal 30, SurveyTrack.build(concept: @concept, points: straight_walk(30) + junk).kept
  end

  # La conversion qui fait foi est celle du SERVEUR : elle passe par
  # `Lambert72.from_wgs84` exact, pas par les coefficients affines servis au
  # navigateur. Ce banc gèle des coordonnées de scène ATTENDUES, calculées à la
  # main depuis l'ancrage et la calibration.
  test "known Yvoir fixes land at the scene coordinates the calibration dictates" do
    # Une diagonale de 20 pas de 10 m vers le nord-est, depuis 100 m au
    # sud-ouest de l'ancrage : une marche plausible, et chaque point connu.
    walk = (0..20).map { |i| fix(-100 + i * 10, -50 + i * 5, at: (1_757_000_000 + i * 5) * 1000) }

    points = SurveyTrack.build(concept: @concept, points: walk).strokes.first["points"]

    assert_equal 2, points.size, "une diagonale droite se réduit à ses extrémités"
    assert_in_delta 0.5 - 100 / WIDTH_M, points.first[0], 1e-3
    assert_in_delta 0.5 + 50 / HEIGHT_M, points.first[1], 1e-3
    assert_in_delta SurveyTrack::PRESSURE, points.first[2], 1e-9
    assert_in_delta 0.5 + 100 / WIDTH_M, points.last[0], 1e-3
    assert_in_delta 0.5 - 50 / HEIGHT_M, points.last[1], 1e-3
  end
end
