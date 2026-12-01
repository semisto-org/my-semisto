require "test_helper"

# #752 — LA SONDE QUI DÉCIDE SI LE TRACÉ LIVE A LE DROIT D'EXISTER.
#
# Le navigateur ne porte pas la math Lambert : il applique une affine calculée
# au serveur, au point d'ancrage. Ce banc mesure ce que cette approximation
# coûte, sur toute l'emprise d'un concept, CONTRE `Lambert72.from_wgs84` exact
# — la seule conversion qui fasse foi. Le seuil est celui de l'issue : 10 cm.
# S'il casse, ce n'est pas le seuil qu'on relève, c'est le tracé live qu'on
# arrête d'afficher.
class GeoAffineTest < ActiveSupport::TestCase
  # Les 4 Sources, Yvoir — le terrain de référence du projet.
  LAT = 50.3283
  LON = 4.8813
  # 15 ha en 16/9 : 400 m × 225 m, l'ordre de grandeur annoncé par l'issue.
  WIDTH_M = 400.0
  HEIGHT_M = 225.0

  setup do
    @anchor_x, @anchor_y = Lambert72.from_wgs84(lat: LAT, lon: LON)
    @concept = Concept.new(width_m: WIDTH_M, height_m: HEIGHT_M,
                           geo: { "anchor" => { "x" => @anchor_x, "y" => @anchor_y },
                                  "grid" => [ [ 100.0, 101.0 ], [ 102.0, 103.0 ] ] })
  end

  test "the Newton inverse returns the very point Lambert72 projected" do
    lat, lon = GeoAffine.wgs84_of(@anchor_x, @anchor_y)

    assert_in_delta LAT, lat, 1e-6, "latitude retrouvée"
    assert_in_delta LON, lon, 1e-6, "longitude retrouvée"
    # Le vrai critère n'est pas le degré mais le mètre : on reprojette.
    x, y = Lambert72.from_wgs84(lat: lat, lon: lon)
    assert_in_delta @anchor_x, x, 0.02
    assert_in_delta @anchor_y, y, 0.02
  end

  test "the inverse works elsewhere in Wallonia too" do
    [ [ 50.8467, 4.3517 ], [ 50.6326, 5.5797 ] ].each do |lat0, lon0|
      x, y = Lambert72.from_wgs84(lat: lat0, lon: lon0)
      lat, lon = GeoAffine.wgs84_of(x, y)
      assert_in_delta lat0, lat, 1e-6
      assert_in_delta lon0, lon, 1e-6
    end
  end

  # LE BANC DE L'ISSUE. On balaie l'emprise entière, coins compris (c'est là que
  # l'écart d'une approximation du premier ordre est maximal), et on mesure la
  # distance AU SOL entre le point que le navigateur dessinerait et celui que le
  # serveur enregistrera.
  test "the affine coefficients stay within 10 cm of the exact projection over the whole extent" do
    affine = @concept.geo_affine
    worst = 0.0

    (-2..2).each do |i|
      (-2..2).each do |j|
        dx = i * WIDTH_M / 4
        dy = j * HEIGHT_M / 4
        lat, lon = GeoAffine.wgs84_of(@anchor_x + dx, @anchor_y + dy)
        exact_x, exact_y = @concept.scene_point_from_wgs84(lat: lat, lon: lon)
        approx_x = 0.5 + affine["x_per_lon"] * (lon - affine["lon"]) + affine["x_per_lat"] * (lat - affine["lat"])
        approx_y = 0.5 + affine["y_per_lon"] * (lon - affine["lon"]) + affine["y_per_lat"] * (lat - affine["lat"])
        worst = [ worst, Math.hypot((approx_x - exact_x) * WIDTH_M, (approx_y - exact_y) * HEIGHT_M) ].max
      end
    end

    assert_operator worst, :<, 0.10,
                    "l'affine dérive de #{(worst * 100).round(2)} cm sur l'emprise — le tracé live ment"
  end

  test "the coefficients carry the sign of the scene: east is +x, north is -y" do
    affine = @concept.geo_affine

    assert_operator affine["x_per_lon"], :>, 0, "aller vers l'est va vers la droite de la scène"
    assert_operator affine["y_per_lat"], :<, 0, "aller vers le nord MONTE, donc Y diminue"
    # L'ordre de grandeur : un degré de longitude vaut ~71 km sous nos latitudes,
    # soit ~178 largeurs de scène de 400 m.
    assert_in_delta 178, affine["x_per_lon"], 5
    assert_in_delta(-494, affine["y_per_lat"], 10)
  end

  test "a scene without anchor or calibration has no affine at all" do
    assert_nil Concept.new(width_m: 40, height_m: 22.5).geo_affine
    assert_nil Concept.new(geo: { "anchor" => { "x" => @anchor_x, "y" => @anchor_y } }).geo_affine
  end

  # L'ancrage EST le centre de la scène : sans cette égalité, tous les points
  # d'un arpentage seraient décalés du même vecteur — le biais constant qui
  # passe une relecture.
  test "the anchor lands exactly at the centre of the scene" do
    x, y = @concept.scene_point_from_wgs84(lat: LAT, lon: LON)

    assert_in_delta 0.5, x, 1e-4
    assert_in_delta 0.5, y, 1e-4
  end

  test "a hundred metres east and north land where the calibration says they should" do
    east_lat, east_lon = GeoAffine.wgs84_of(@anchor_x + 100, @anchor_y)
    x, y = @concept.scene_point_from_wgs84(lat: east_lat, lon: east_lon)
    assert_in_delta 0.5 + 100 / WIDTH_M, x, 1e-3
    assert_in_delta 0.5, y, 1e-3

    north_lat, north_lon = GeoAffine.wgs84_of(@anchor_x, @anchor_y + 50)
    x, y = @concept.scene_point_from_wgs84(lat: north_lat, lon: north_lon)
    assert_in_delta 0.5, x, 1e-3
    assert_in_delta 0.5 - 50 / HEIGHT_M, y, 1e-3
  end
end
