# 7b.4-V1.x T8 (ISC-529, D13) — le client Immich, EN LECTURE SEULE.
#
# Parti pris du PRD : l'album de chantier vit dans Immich (photos.semisto.org),
# pas dans Terranova. On le lit, on le projette sur le plan, on n'y écrit
# jamais — pas d'upload, pas de suppression, pas de tag.
#
# CONTRAT VÉRIFIÉ CONTRE L'INSTANCE RÉELLE le 2026-08-11 (et non deviné) :
#   • `GET /api/albums` → [{ id, albumName, assetCount }]
#   • `GET /api/albums/{id}` renvoie `assets: []` sur cette version — la liste
#     des médias NE PASSE PAS par là. Piège coûteux si on lui fait confiance.
#   • `POST /api/search/metadata` `{albumIds:[…], withExif: true, page:, size:}`
#     → `{assets: {items: […], total, nextPage}}` — et `withExif: true` est LA
#     clé : sans lui, `exifInfo` revient vide et il faudrait un GET par média
#     (263 requêtes pour un album réel).
#   • miniature : `GET /api/assets/{id}/thumbnail` ; aperçu plein écran :
#     la même route avec `?size=preview` (cf. `PREVIEW_SIZE`).
#
# CE QUE `exifInfo` NE DONNE PAS, et qui a été cherché (#1327, ISC-1397) : le
# CAP DE PRISE DE VUE. Le champ EXIF `GPSImgDirection` existe dans les fichiers
# de beaucoup de téléphones, mais Immich ne le projette pas dans `exifInfo` —
# on y trouve `latitude`, `longitude`, `dateTimeOriginal`, `description`,
# l'objectif et l'exposition, et rien qui dise où l'appareil REGARDAIT. Sans
# cap, la position d'une plante DANS le cadre ne se projette pas au sol : la
# détection pose donc le plant au point de la photo, et rien de plus (on ne
# fabrique pas une précision qu'on n'a pas). Le jour où Immich l'exposera, c'est
# ici que le champ entrera.
#
# Sans configuration (`IMMICH_URL` / `IMMICH_API_KEY`), le client se déclare
# `configured? == false` : l'écran le dit, il n'invente pas un album vide.
class ImmichClient
  PAGE_SIZE = 250
  MAX_PAGES = 12 # garde-fou : ~3 000 médias, au-delà on tronque et on le DIT

  Media = Data.define(:id, :kind, :duration, :taken_at, :caption, :latitude, :longitude) do
    def located? = latitude.present? && longitude.present?
    def video? = kind == "VIDEO"

    # Immich range la durée en « HH:MM:SS.mmm ». Ce champ existait depuis le
    # premier jour et n'était lu nulle part : une vidéo se présentait comme une
    # photo, et son poids de temps restait invisible.
    def duration_seconds
      parts = duration.to_s.split(":")
      return nil unless parts.size == 3

      heures, minutes, secondes = parts
      valeur = (heures.to_i * 3600) + (minutes.to_i * 60) + secondes.to_f
      valeur.positive? ? valeur : nil
    end
  end

  # Une tranche d'octets de vidéo, avec ce qu'il faut pour la re-servir telle
  # quelle au navigateur (cf. `video_chunk`).
  VideoChunk = Data.define(:status, :body, :content_type, :content_range, :total_bytes)

  class Error < StandardError; end

  def self.configured? = new.configured?

  def initialize(url: ENV["IMMICH_URL"], api_key: ENV["IMMICH_API_KEY"])
    @url = url.to_s.chomp("/")
    @api_key = api_key.to_s
  end

  def configured? = @url.present? && @api_key.present?

  # Triés par NOM, insensiblement à la casse et aux accents. Immich rend ses
  # albums dans l'ordre de sa base ; un sélecteur de trente albums non triés se
  # parcourt à l'œil, un par un. Le tri vit ICI plutôt que dans la vue : tout
  # appelant de `albums` veut le même ordre, et `album(id)` s'en sert aussi.
  def albums
    get("/api/albums")
      .map { |a| { id: a["id"], name: a["albumName"], count: a["assetCount"].to_i } }
      .sort_by { |a| I18n.transliterate(a[:name].to_s).downcase }
  end

  def album(id)
    albums.find { |a| a[:id] == id }
  end

  # Tous les médias d'un album, EXIF compris. Retourne [medias, tronqué?].
  def album_media(album_id)
    medias = []
    page = 1
    tronque = false

    MAX_PAGES.times do |tour|
      body = post("/api/search/metadata",
                  { albumIds: [ album_id ], withExif: true, page: page, size: PAGE_SIZE })
      assets = body.dig("assets", "items") || []
      medias.concat(assets.map { |a| to_media(a) })

      # PIÈGE VÉRIFIÉ : `nextPage` revient en CHAÎNE ("2") alors que le même
      # champ `page` est REFUSÉ s'il n'est pas un nombre (« expected number,
      # received string »). Aucun mock n'aurait montré ça.
      next_page = body.dig("assets", "nextPage").presence
      break if next_page.nil?

      page = next_page.to_i
      # Tronqué SEULEMENT si on s'arrête alors qu'il reste des pages — le drapeau
      # sert à le DIRE à l'écran, il ne doit pas crier au loup.
      tronque = true if tour == MAX_PAGES - 1
    end

    [ medias, tronque ]
  end

  def thumbnail_url(asset_id) = "#{@url}/api/assets/#{asset_id}/thumbnail"

  # ── #1327 (ISC-1395) — L'APERÇU, ET POURQUOI LA MINIATURE NE SUFFIT PAS ────
  #
  # La miniature d'Immich est calibrée pour une grille : son côté long tourne
  # autour de 250 px. C'est assez pour reconnaître une photo qu'on a prise
  # soi-même ; c'est trop peu pour qu'un modèle de vision distingue un
  # cassissier d'un groseillier. Immich sert la MÊME route avec
  # `?size=preview` — le rendu « plein écran » de son visualiseur, dont le côté
  # long tourne autour de 1440 px, c'est-à-dire exactement la borne utile du
  # modèle (`NovaFiles::MAX_IMAGE_EDGE` = 1568).
  #
  # C'est un GET, comme tout ce que ce fichier sait faire : l'invariant « aucune
  # écriture dans Immich, jamais » n'est pas entamé. Et on ne va JAMAIS chercher
  # l'original (`/api/assets/{id}/original`) : une photo de reflex pèse 40 Mo,
  # que le modèle réduirait de toute façon — et le piège du VPS (Cloudflare
  # coupe au-delà de 100 Mo) attend juste derrière.
  PREVIEW_SIZE = "preview".freeze

  def preview_url(asset_id) = "#{thumbnail_url(asset_id)}?size=#{PREVIEW_SIZE}"

  # Les OCTETS d'une miniature. Le navigateur ne peut pas porter `x-api-key` sur
  # un `<img>` : c'est Terranova qui va la chercher et la sert. La clé reste au
  # serveur — la mettre dans une URL la rendrait publique.
  def thumbnail(asset_id) = image_bytes(thumbnail_url(asset_id))

  def preview(asset_id) = image_bytes(preview_url(asset_id))

  # L'aperçu quand il existe, la miniature sinon. Une instance plus ancienne (ou
  # un asset dont la dérivée n'est pas encore calculée) répond en erreur à
  # `?size=preview` ; dégrader vers la miniature vaut mieux que ne rien lire, et
  # l'appelant n'a pas à connaître les versions d'Immich.
  def preview_or_thumbnail(asset_id) = preview(asset_id) || thumbnail(asset_id)

  # ── ISC-928 (#1050) — LES OCTETS D'UNE VIDÉO, PAR TRANCHES BORNÉES ──────────
  #
  # Même contrainte que la miniature : le navigateur ne peut pas porter
  # `x-api-key` sur un `<video src>`, donc c'est Terranova qui va chercher les
  # octets. Mais une vidéo n'est pas une miniature — un clip de drone pèse des
  # dizaines de méga-octets, et `Net::HTTP` charge en MÉMOIRE ce qu'il rapporte.
  # Relayer une vidéo entière, c'est mettre 400 Mo dans le processus Puma pour
  # une seule visite.
  #
  # D'où le service PAR TRANCHES, qui est exactement ce que fait un lecteur
  # vidéo : on borne toujours la plage demandée à `CHUNK_BYTES`, on répond 206
  # avec son `Content-Range`, et le navigateur redemande la suite lui-même. Le
  # pic mémoire est donc plafonné, quelle que soit la taille du fichier — et le
  # déplacement du curseur marche, parce qu'on relaie la plage demandée.
  #
  # LE GARDE-FOU : si Immich IGNORE la plage et répond 200 avec le fichier
  # entier, on refuse plutôt que de le charger. Un `nil` fait rendre au
  # contrôleur un 502, que la visionneuse traduit par son échappatoire vers
  # Immich — jamais un lecteur muet.
  CHUNK_BYTES = 2 * 1024 * 1024
  MAX_UNRANGED_BYTES = 8 * 1024 * 1024

  def video_url(asset_id) = "#{@url}/api/assets/#{asset_id}/video/playback"

  def video_chunk(asset_id, range: nil)
    ensure_configured!
    uri = URI.parse(video_url(asset_id))
    request = Net::HTTP::Get.new(uri)
    request["x-api-key"] = @api_key
    request["Range"] = bounded_range(range)

    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                    open_timeout: 5, read_timeout: 30) do |http|
      http.request(request) do |response|
        return nil unless response.is_a?(Net::HTTPPartialContent) || response.is_a?(Net::HTTPOK)
        # Immich a ignoré la plage : on ne charge pas un film en mémoire.
        return nil if response.is_a?(Net::HTTPOK) && response["Content-Length"].to_i > MAX_UNRANGED_BYTES

        body = +""
        response.read_body { |morceau| body << morceau }
        return VideoChunk.new(
          status: response.is_a?(Net::HTTPPartialContent) ? 206 : 200,
          body: body,
          content_type: response["Content-Type"].presence || "video/mp4",
          content_range: response["Content-Range"].presence,
          total_bytes: response["Content-Range"].to_s[%r{/(\d+)\z}, 1]&.to_i
        )
      end
    end
  end

  def web_url(asset_id) = "#{@url}/photos/#{asset_id}"
  def album_web_url(album_id) = "#{@url}/albums/#{album_id}"

  private

  # « bytes=1048576-» → « bytes=1048576-3145727 ». Sans borne haute, un
  # navigateur qui demande « tout depuis 0 » ferait rapporter le fichier entier.
  def bounded_range(range)
    debut, fin = range.to_s[/bytes=(\d*)-(\d*)/, 1], range.to_s[/bytes=(\d*)-(\d*)/, 2]
    depart = debut.to_s.empty? ? 0 : debut.to_i
    plafond = depart + CHUNK_BYTES - 1
    arrivee = fin.to_s.empty? ? plafond : [ fin.to_i, plafond ].min
    "bytes=#{depart}-#{arrivee}"
  end

  # Le GET d'une dérivée d'image, partagé par la miniature et l'aperçu. `nil`
  # (et non une exception) sur un non-2xx : les deux appelants savent dégrader,
  # et une miniature manquante n'est pas une panne de la page.
  def image_bytes(url)
    ensure_configured!
    uri = URI.parse(url)
    request = Net::HTTP::Get.new(uri)
    request["x-api-key"] = @api_key
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                               open_timeout: 5, read_timeout: 20) { |http| http.request(request) }
    return nil unless response.is_a?(Net::HTTPSuccess)

    { body: response.body, content_type: response["Content-Type"].presence || "image/jpeg" }
  end

  def to_media(asset)
    exif = asset["exifInfo"] || {}
    Media.new(
      id: asset["id"], kind: asset["type"], duration: asset["duration"],
      taken_at: parse_time(exif["dateTimeOriginal"] || asset["fileCreatedAt"]),
      # Immich range le nom de fichier dans `description` quand il n'y a pas de
      # légende : ce n'est pas une légende, et l'afficher comme telle mentirait.
      caption: meaningful_caption(exif["description"], asset["originalFileName"]),
      latitude: exif["latitude"], longitude: exif["longitude"]
    )
  end

  def meaningful_caption(description, filename)
    value = description.to_s.strip
    return nil if value.blank? || value == filename.to_s.strip
    value
  end

  def parse_time(value) = value.present? ? Time.zone.parse(value.to_s) : nil

  def get(path)
    ensure_configured!
    request(Net::HTTP::Get.new(uri_for(path)))
  end

  def post(path, payload)
    ensure_configured!
    request = Net::HTTP::Post.new(uri_for(path))
    request["Content-Type"] = "application/json"
    request.body = payload.to_json
    request(request)
  end

  def uri_for(path) = URI.parse("#{@url}#{path}")

  def ensure_configured!
    raise Error, "Immich n'est pas configuré" unless configured?
  end

  def request(request)
    request["x-api-key"] = @api_key
    request["Accept"] = "application/json"
    uri = request.uri
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                               open_timeout: 5, read_timeout: 20) { |http| http.request(request) }
    raise Error, "Immich #{response.code} — #{response.body.to_s[0, 300]}" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)
  rescue JSON::ParserError => e
    raise Error, "Immich : réponse illisible (#{e.message})"
  end
end
