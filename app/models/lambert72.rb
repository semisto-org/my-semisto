# Conversion WGS84 (le GPS d'une photo drone) → Lambert 72 / EPSG:31370 (le
# repère de TOUTES les données SPW). Sans elle, les coordonnées d'un cliché ne
# servent à rien : WalOnMap ne parle que Lambert.
#
# Deux étapes : un changement de datum WGS84 → BD72 (Helmert 7 paramètres,
# EPSG:15929) puis la projection conique conforme de Lambert 2SP (EPSG 9802)
# sur l'ellipsoïde International 1924.
#
# ⚠ Les rotations ne sont PAS inversées quand on inverse la transformation —
# les paramètres EPSG:15929 sont publiés en convention Coordinate Frame, pas
# Position Vector. Les inverser « logiquement » donne un biais CONSTANT de 66 m,
# assez discret pour passer une relecture et assez gros pour poser un projet
# dans le champ du voisin. Vérifié à 1 mm contre le GeometryServer officiel du
# SPW sur trois points (Yvoir, Bruxelles, Liège) — voir le test, qui gèle les
# valeurs de référence renvoyées par ce service.
class Lambert72
  WGS84_A = 6378137.0
  WGS84_F = 1 / 298.257223563
  INTL_A  = 6378388.0            # International 1924 (Hayford), l'ellipsoïde de BD72
  INTL_F  = 1 / 297.0

  # BD72 → WGS84 (EPSG:15929). On négate translations et facteur d'échelle
  # pour aller dans l'autre sens ; les rotations gardent leur signe (cf. supra).
  TX = -106.868628
  TY = 52.297783
  TZ = -103.723893
  RX = -0.336570 / 3600 * Math::PI / 180
  RY = 0.456955 / 3600 * Math::PI / 180
  RZ = -1.842183 / 3600 * Math::PI / 180
  DS = -1.2747e-6

  LAT1 = (49 + 50 / 60.0 + 0.00204 / 3600) * Math::PI / 180  # parallèle standard sud
  LAT2 = (51 + 10 / 60.0 + 0.00204 / 3600) * Math::PI / 180  # parallèle standard nord
  LATF = 90 * Math::PI / 180                                  # origine : le pôle
  LONF = (4 + 22 / 60.0 + 2.952 / 3600) * Math::PI / 180
  FALSE_EASTING = 150000.013
  FALSE_NORTHING = 5400088.438

  # L'emprise (large) de la Wallonie en Lambert 72 — un GPS hors zone signale
  # une photo prise ailleurs, pas une coordonnée à ancrer sur du WalOnMap.
  X_RANGE = (20_000.0..300_000.0)
  Y_RANGE = (20_000.0..175_000.0)

  class << self
    # → [x, y] en mètres Lambert 72, arrondis au centimètre.
    def from_wgs84(lat:, lon:)
      lat_bd, lon_bd = to_bd72(lat * Math::PI / 180, lon * Math::PI / 180)
      project(lat_bd, lon_bd)
    end

    # Le point tombe-t-il dans la couverture des géoservices wallons ?
    def in_wallonia?(x, y) = X_RANGE.cover?(x.to_f) && Y_RANGE.cover?(y.to_f)

    private

    # Datum shift par les coordonnées cartésiennes géocentriques.
    def to_bd72(lat, lon)
      e2 = 2 * WGS84_F - WGS84_F**2
      bare = WGS84_A / Math.sqrt(1 - e2 * Math.sin(lat)**2)
      x = bare * Math.cos(lat) * Math.cos(lon)
      y = bare * Math.cos(lat) * Math.sin(lon)
      z = bare * (1 - e2) * Math.sin(lat)

      s = 1 - DS
      xb = -TX + s * (x - RZ * y + RY * z)
      yb = -TY + s * (RZ * x + y - RX * z)
      zb = -TZ + s * (-RY * x + RX * y + z)

      geodetic(xb, yb, zb)
    end

    # Cartésien → géodésique sur International 1924. La latitude converge en
    # quelques tours (l'aplatissement est faible) ; 12 itérations = large marge.
    def geodetic(x, y, z)
      e2 = 2 * INTL_F - INTL_F**2
      p = Math.hypot(x, y)
      lat = Math.atan2(z, p * (1 - e2))
      12.times do
        bare = INTL_A / Math.sqrt(1 - e2 * Math.sin(lat)**2)
        lat = Math.atan2(z + e2 * bare * Math.sin(lat), p)
      end
      [ lat, Math.atan2(y, x) ]
    end

    def project(lat, lon)
      e2 = 2 * INTL_F - INTL_F**2
      e = Math.sqrt(e2)
      m = ->(phi) { Math.cos(phi) / Math.sqrt(1 - e2 * Math.sin(phi)**2) }
      t = ->(phi) do
        Math.tan(Math::PI / 4 - phi / 2) /
          ((1 - e * Math.sin(phi)) / (1 + e * Math.sin(phi)))**(e / 2)
      end

      n = (Math.log(m.call(LAT1)) - Math.log(m.call(LAT2))) /
          (Math.log(t.call(LAT1)) - Math.log(t.call(LAT2)))
      f = m.call(LAT1) / (n * t.call(LAT1)**n)
      r = INTL_A * f * t.call(lat)**n
      rf = INTL_A * f * t.call(LATF)**n
      theta = n * (lon - LONF)

      [ (FALSE_EASTING + r * Math.sin(theta)).round(2),
        (FALSE_NORTHING + rf - r * Math.cos(theta)).round(2) ]
    end
  end
end
