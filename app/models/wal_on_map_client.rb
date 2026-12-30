# 7b.4-V1 T8b (ISC-500) — le client des géoservices publics SPW (WalOnMap).
# La grille d'altitudes vient du MNT LiDAR 2021-2022 (MapServer `identify`
# point par point, parallélisé — le service n'offre pas d'échantillonnage en
# lot) ; les images (ortho, hillshade, MNS) sont des URLs `export` MapServer
# servies directement au navigateur. Les tests stubent `fetch_grid` — aucun
# appel réseau au banc. Un seul fetch par projet : le cache fait le reste.
class WalOnMapClient
  BASE = "https://geoservices.wallonie.be/arcgis/rest/services".freeze
  MNT = "#{BASE}/RELIEF/WALLONIE_MNT_2021_2022/MapServer".freeze
  SOURCE_LABEL = "Source : SPW, MNT LiDAR 2021-2022".freeze

  # Le service PUBLIC ne tient pas la rafale. Retour de Michael du 2026-08-12 sur
  # « Les 4 Sources » : on saisit l'ancrage, ça tourne longtemps, ça échoue. Les
  # logs de production nomment le coupable — `HTTP 504`, `HTTP 502`,
  # `Net::ReadTimeout` : huit fils lançant 144 `identify` d'affilée faisaient
  # rendre les armes au Géoportail, et UN pixel refusé emportait toute la grille
  # (`Thread#join` relève l'exception du fil). Trois mesures, dans cet ordre
  # d'importance : on tape moins fort (4 fils), on borne l'attente (sans timeout
  # explicite, `Net::HTTP` attend 60 s par requête — d'où « ça charge
  # longtemps »), et un pixel manquant ne tue plus le relevé : il est réessayé,
  # puis comblé par ses voisins. Le relief ne bouge pas : chaque point est mis en
  # cache, donc une reprise après échec est quasi instantanée et deux jardins de
  # la même commune se partagent le relevé.
  THREADS = 4
  ATTEMPTS = 3
  OPEN_TIMEOUT = 4
  READ_TIMEOUT = 8
  POINT_CACHE_TTL = 90.days
  # Au-delà de ce taux de pixels perdus, on refuse de dessiner : des courbes de
  # niveau interpolées sur un tiers de trous ne sont plus un relevé, c'est un
  # dessin. L'écran dit alors que le Géoportail ne répond pas.
  MAX_MISSING_RATIO = 0.15

  Unavailable = Class.new(StandardError)

  # F5 — les services d'image ne sont plus trois constantes ici mais le
  # CATALOGUE (`WalOnMapLayers`), que le hub restreint à ce qu'il veut avoir
  # sous la main. Ce client reste ce qu'il était : celui qui parle au Géoportail.

  # La grille d'altitudes de l'emprise (bbox Lambert 72), `cols`×`rows` points
  # `identify` (ligne 0 = nord). 16×9 ≈ 144 requêtes, parallélisées, UNE fois.
  def self.fetch_grid(xmin:, ymin:, xmax:, ymax:, cols: 16, rows: 9)
    coords = []
    (0...rows).each do |r|
      (0...cols).each do |c|
        x = xmin + (xmax - xmin) * c / (cols - 1.0)
        y = ymax - (ymax - ymin) * r / (rows - 1.0)
        coords << [ r, c, x, y ]
      end
    end
    grid = Array.new(rows) { Array.new(cols) }
    coords.each_slice((coords.size / THREADS.to_f).ceil).map do |batch|
      Thread.new do
        batch.each { |r, c, x, y| grid[r][c] = sample_altitude(x, y, bbox: [ xmin, ymin, xmax, ymax ]) }
      end
    end.each(&:join)

    missing = grid.sum { |row| row.count(&:nil?) }
    if missing > (coords.size * MAX_MISSING_RATIO).ceil
      raise Unavailable, "#{missing} points sur #{coords.size} refusés par le Géoportail"
    end
    fill_holes(grid)
  end

  # Un trou isolé se comble par la moyenne de ses voisins connus — sur une maille
  # de 144 points, une altitude manquante est encadrée par huit mesures. On
  # itère : deux trous côte à côte se comblent au second tour.
  def self.fill_holes(grid)
    rows, cols = grid.size, grid.first.size
    loop do
      holes = (0...rows).to_a.product((0...cols).to_a).select { |r, c| grid[r][c].nil? }
      break if holes.empty?
      progresses = false
      holes.each do |r, c|
        neighbours = [ -1, 0, 1 ].product([ -1, 0, 1 ]).filter_map do |dr, dc|
          next if dr.zero? && dc.zero?
          grid.dig(r + dr, c + dc) if (0...rows).cover?(r + dr) && (0...cols).cover?(c + dc)
        end.compact
        next if neighbours.empty?
        grid[r][c] = (neighbours.sum / neighbours.size).round(2)
        progresses = true
      end
      # Grille entièrement vide : on ne peut rien inventer (cas déjà écarté par
      # le seuil ci-dessus, mais une boucle infinie serait pire qu'une erreur).
      break unless progresses
    end
    grid.map { |row| row.map { |v| v || 0.0 } }
  end

  # Le relief ne change pas : un point relevé est un point relevé pour de bon.
  # `Rails.cache.fetch` ne mémorise pas `nil` — un échec n'est donc jamais gelé,
  # et la reprise repart du réseau pour ce pixel-là seulement.
  def self.sample_altitude(x, y, bbox:)
    Rails.cache.fetch("walonmap/mnt/#{x.round(1)}/#{y.round(1)}", expires_in: POINT_CACHE_TTL) do
      request_altitude(x, y, bbox: bbox)
    end
  end

  def self.request_altitude(x, y, bbox:)
    query = URI.encode_www_form(
      geometry: { x: x, y: y, spatialReference: { wkid: 31370 } }.to_json,
      geometryType: "esriGeometryPoint", layers: "all", tolerance: 1,
      mapExtent: bbox.join(","), imageDisplay: "100,100,96",
      returnGeometry: false, f: "json"
    )
    uri = URI("#{MNT}/identify?#{query}")
    attempt = 0
    begin
      attempt += 1
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https",
                                 open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
        http.request(Net::HTTP::Get.new(uri))
      end
      raise Unavailable, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      value = JSON.parse(response.body).dig("results", 0, "attributes", "Stretch.Pixel Value")
      Float(value)
    rescue ArgumentError, TypeError
      0.0 # pixel hors couverture (NoData) — c'est une MESURE, pas un échec
    rescue Unavailable, Net::ReadTimeout, Net::OpenTimeout, Errno::ECONNRESET,
           Errno::ECONNREFUSED, SocketError, JSON::ParserError => e
      if attempt < ATTEMPTS
        sleep(0.3 * attempt)
        retry
      end
      Rails.logger.warn("WalOnMap: pixel abandonné après #{attempt} essais — #{e.class}")
      nil
    end
  end

  # L'URL d'image d'un calque pour l'emprise — le navigateur la charge
  # directement (usage public du service, cache HTTP navigateur).
  def self.image_url(kind, xmin:, ymin:, xmax:, ymax:, width: 1600, height: 900)
    layer = WalOnMapLayers.find(kind)
    raise KeyError, "calque WalOnMap inconnu : #{kind}" if layer.nil? || layer.service.nil?

    params = {
      bbox: [ xmin, ymin, xmax, ymax ].join(","),
      bboxSR: 31370, imageSR: 31370, size: "#{width},#{height}",
      format: "png", transparent: true, f: "image"
    }
    # Les couches thématiques ne dessinent qu'à l'intérieur de leur plage
    # d'échelles : `dpi` demande le rendu à une échelle plus petite, à emprise
    # INCHANGÉE (voir l'en-tête de WalOnMapLayers).
    params[:dpi] = layer.dpi if layer.dpi
    "#{BASE}/#{layer.service}/MapServer/export?#{URI.encode_www_form(params)}"
  end
end
