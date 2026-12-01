# #752 — LES COEFFICIENTS AFFINES WGS84 → SCÈNE, calculés au point d'ancrage.
#
# Pourquoi ils existent. Pendant un arpentage, le navigateur reçoit un point
# GPS par seconde et doit le poser sur le plan TOUT DE SUITE : sans réponse
# visible, le designer ne sait pas s'il enregistre quelque chose. Un aller-
# retour serveur par point est exclu (le GPS marche sans réseau, pas le
# serveur), et porter la math Lambert en JavaScript l'est encore plus — c'est
# elle qui décide où un projet atterrit, elle est vérifiée au millimètre contre
# le GeometryServer du SPW, et un second exemplaire dériverait sans bruit.
#
# La sortie : la dérivée première de la projection AU POINT D'ANCRAGE. Sur
# l'emprise d'un concept (15 ha ≈ 400 m de côté), une projection conique
# conforme est affine à quelques millimètres près — la courbure vaut L²/2R,
# soit 3 mm sur 200 m. Le test gèle l'écart mesuré contre `Lambert72.from_wgs84`
# exact ; le client dessine, le SERVEUR fait foi à l'enregistrement.
#
# ⚠ Le client n'a QUE l'affichage. Ce que `SurveyTrack` persiste passe par la
# conversion exacte, jamais par ces coefficients.
class GeoAffine
  # Le pas des différences centrées. `Lambert72.from_wgs84` arrondit au
  # centimètre : un pas trop court transforme cet arrondi en bruit sur la
  # dérivée (1 cm sur 11 m de pas = 1 pour mille). 0,005° vaut ~550 m en
  # latitude et ~350 m en longitude sous nos latitudes — l'arrondi n'y pèse
  # plus que 2 pour cent mille, et la troncature d'ordre 2 de la différence
  # centrée reste sous le millimètre.
  STEP_DEG = 0.005

  # Le centre approximatif de la Wallonie : le point de départ de l'inversion.
  # Newton converge en trois tours depuis n'importe où dans la zone.
  SEED_LAT = 50.5
  SEED_LON = 4.5
  NEWTON_ROUNDS = 8
  NEWTON_EPSILON_M = 0.005 # une moitié d'arrondi : en deçà, plus rien à gagner

  class << self
    # Les coefficients pour une scène ancrée. `anchor_x`/`anchor_y` sont le
    # CENTRE de la scène en Lambert 72 ; `width_m`/`height_m` son étendue réelle.
    # Clés en chaînes : ce hash part tel quel dans un data-attribute JSON.
    #
    # Convention de la scène (identique à `Concept#scene_point_from_lambert`) :
    # fractions 0..1, origine en haut à gauche, Y vers le BAS — d'où le signe
    # négatif sur les coefficients Y, le nord étant les Y Lambert croissants.
    def for(anchor_x:, anchor_y:, width_m:, height_m:)
      lat, lon = wgs84_of(anchor_x, anchor_y)
      (dx_dlon, dx_dlat), (dy_dlon, dy_dlat) = jacobian(lat, lon)
      {
        "lat" => lat, "lon" => lon,
        "x_per_lon" => dx_dlon / width_m, "x_per_lat" => dx_dlat / width_m,
        "y_per_lon" => -dy_dlon / height_m, "y_per_lat" => -dy_dlat / height_m
      }
    end

    # L'inverse de `Lambert72.from_wgs84`, par Newton sur la fonction ELLE-MÊME.
    #
    # Écrire la projection inverse à la main serait un deuxième exemplaire de la
    # math — donc un deuxième endroit où le piège des rotations Coordinate Frame
    # peut se reglisser, et cette fois sans le GeometryServer du SPW pour
    # l'attraper. Newton n'appelle que la fonction directe : si elle est juste,
    # l'inverse l'est ; si elle bouge, l'inverse suit.
    def wgs84_of(x, y)
      lat = SEED_LAT
      lon = SEED_LON
      NEWTON_ROUNDS.times do
        fx, fy = Lambert72.from_wgs84(lat: lat, lon: lon)
        rx = x - fx
        ry = y - fy
        break if Math.hypot(rx, ry) < NEWTON_EPSILON_M
        (a, b), (c, d) = jacobian(lat, lon)
        det = a * d - b * c
        break if det.zero?
        lon += (d * rx - b * ry) / det
        lat += (-c * rx + a * ry) / det
      end
      [ lat, lon ]
    end

    private

    # [[∂x/∂lon, ∂x/∂lat], [∂y/∂lon, ∂y/∂lat]] en mètres Lambert par degré.
    def jacobian(lat, lon)
      xe, ye = Lambert72.from_wgs84(lat: lat, lon: lon + STEP_DEG)
      xw, yw = Lambert72.from_wgs84(lat: lat, lon: lon - STEP_DEG)
      xn, yn = Lambert72.from_wgs84(lat: lat + STEP_DEG, lon: lon)
      xs, ys = Lambert72.from_wgs84(lat: lat - STEP_DEG, lon: lon)
      span = 2 * STEP_DEG
      [ [ (xe - xw) / span, (xn - xs) / span ],
        [ (ye - yw) / span, (yn - ys) / span ] ]
    end
  end
end
