require "test_helper"

# La conversion GPS → Lambert 72 est le maillon qui décide OÙ un projet
# atterrit sur les données SPW. Les valeurs de référence ci-dessous ne sont pas
# calculées par nous : ce sont les réponses du GeometryServer officiel du SPW
# (Utilities/Geometry/project, inSR=4326 outSR=31370, transformation 15929
# appliquée en sens inverse), gelées ici. Si ce test casse, c'est la formule
# qui a bougé — pas la référence.
class Lambert72Test < ActiveSupport::TestCase
  # [lat, lon, x attendu, y attendu, nom]
  CONTROL_POINTS = [
    [ 50.3283, 4.8813, 186494.891, 113162.018, "Yvoir" ],
    [ 50.8467, 4.3517, 148799.082, 170699.690, "Bruxelles" ],
    [ 50.6326, 5.5797, 235666.836, 147582.935, "Liège" ]
  ].freeze

  test "matches the SPW geometry service to the centimetre" do
    CONTROL_POINTS.each do |lat, lon, expected_x, expected_y, name|
      x, y = Lambert72.from_wgs84(lat: lat, lon: lon)
      assert_in_delta expected_x, x, 0.01, "#{name} : X dérive"
      assert_in_delta expected_y, y, 0.01, "#{name} : Y dérive"
    end
  end

  # Le piège qui a coûté le plus cher : inverser les rotations Helmert donne un
  # biais CONSTANT d'environ 66 m. Constant = invisible à l'œil sur une carte,
  # et pourtant un projet posé 66 m à côté. On verrouille l'ordre de grandeur.
  test "does not carry the 66 m constant bias of the wrong Helmert convention" do
    x, y = Lambert72.from_wgs84(lat: 50.3283, lon: 4.8813)
    assert_in_delta 186494.891, x, 1.0
    assert_in_delta 113162.018, y, 1.0
  end

  test "recognises coordinates inside and outside Wallonia" do
    assert Lambert72.in_wallonia?(186494.891, 113162.018)
    assert_not Lambert72.in_wallonia?(*Lambert72.from_wgs84(lat: 48.8566, lon: 2.3522)) # Paris
  end

  test "a shift of a tenth of a degree of latitude moves about 11 km north" do
    x1, y1 = Lambert72.from_wgs84(lat: 50.3283, lon: 4.8813)
    x2, y2 = Lambert72.from_wgs84(lat: 50.4283, lon: 4.8813)
    assert_in_delta 11_100, y2 - y1, 100
    # X bouge de ~77 m et c'est correct : à 4,88°E on est à un demi-degré du
    # méridien central, et une projection conique fait converger les méridiens.
    # Une grille où X ne bougerait PAS ici serait le vrai signe d'un bug.
    assert_in_delta(-77, x2 - x1, 15)
  end
end
