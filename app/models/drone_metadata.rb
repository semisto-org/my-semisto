# Ce qu'une photo de drone sait d'elle-même : où elle a été prise, et vers où
# la caméra regardait. DJI écrit ça dans un paquet XMP en clair au début du
# JPEG — pas besoin d'exiftool, on lit le texte.
#
# Sert deux suggestions dans l'éditeur, jamais une contrainte : l'angle qui
# remet le cliché nord en haut, et le centre du terrain en Lambert 72. Michael
# garde la main sur les deux (un vol oblique, un recadrage, un cliché d'un
# autre drone : l'automatique se trompe, la molette tranche).
class DroneMetadata
  # Le paquet XMP vit dans les premiers segments APP1 ; inutile de charger les
  # 20 Mo d'un cliché 4K pour lire son en-tête.
  HEAD_BYTES = 256 * 1024
  XMP_RANGE = /<x:xmpmeta.*?<\/x:xmpmeta>/m

  # Les deux écritures DJI cohabitent selon les modèles : attribut XML sur
  # rdf:Description, ou élément enfant. On accepte les deux d'un coup.
  def self.field(xmp, name)
    match = xmp[/drone-dji:#{name}\s*=\s*"([^"]*)"/, 1] ||
            xmp[/<drone-dji:#{name}>([^<]*)</, 1]
    return nil if match.blank?
    Float(match.strip)
  rescue ArgumentError, TypeError
    nil
  end

  # → DroneMetadata ou nil si le cliché ne dit rien d'exploitable.
  #
  # UNE seule ouverture du blob : `blob.open` recopie le fichier entier dans un
  # tempfile, et un fond de plan est parfois une orthomosaïque de 80 Mo — deux
  # ouvertures, c'était 160 Mo de copie pour lire quelques attributs.
  def self.extract(blob)
    xmp = nil
    optics = {}
    blob.open do |file|
      xmp = scan_xmp(file)
      optics = read_optics(file) if xmp.present?
    end
    return nil if xmp.blank?
    data = new(
      yaw: field(xmp, "GimbalYawDegree"),
      pitch: field(xmp, "GimbalPitchDegree"),
      altitude: field(xmp, "RelativeAltitude"),
      lat: field(xmp, "GpsLatitude") || field(xmp, "Latitude"),
      lon: field(xmp, "GpsLongitude") || field(xmp, "Longitude"),
      focal_px: field(xmp, "CalibratedFocalLength"),
      focal_35mm: optics[:focal_35mm],
      image_width: optics[:width],
      image_height: optics[:height]
    )
    data.any? ? data : nil
  rescue StandardError => e
    Rails.logger.warn("DroneMetadata: #{e.class} #{e.message}")
    nil
  end

  # Dimensions et focale équivalente 35 mm, via vips. Tout est optionnel : une
  # image illisible (ou pas une image) ne doit pas faire échouer la lecture du
  # XMP, qui porte déjà l'orientation et la position.
  EXIF_FOCAL_KEYS = %w[
    exif-ifd2-FocalLengthIn35mmFilm
    exif-ifd0-FocalLengthIn35mmFilm
  ].freeze

  def self.read_optics(file)
    image = Vips::Image.new_from_file(file.path, access: :sequential)
    { width: image.width, height: image.height, focal_35mm: exif_focal_35mm(image) }
  rescue StandardError
    {}
  end

  # vips rend l'EXIF en texte « 24 (24, Short, 1 components, 2 bytes) » : on
  # prend le premier nombre.
  def self.exif_focal_35mm(image)
    EXIF_FOCAL_KEYS.each do |key|
      raw = begin
        image.get(key)
      rescue StandardError
        nil
      end
      value = raw.to_s[/-?\d+(?:\.\d+)?/]
      return Float(value) if value.present?
    end
    nil
  end

  # Le paquet XMP vit dans les premiers segments : on lit l'en-tête, pas les
  # 80 Mo. `rewind` ensuite, parce que vips relit le même descripteur.
  def self.scan_xmp(file)
    head = file.read(HEAD_BYTES).to_s
    file.rewind
    head.force_encoding(Encoding::BINARY)[XMP_RANGE]&.force_encoding(Encoding::UTF_8)&.scrub
  end

  attr_reader :yaw, :pitch, :altitude, :lat, :lon, :focal_px, :focal_35mm, :image_width, :image_height

  def initialize(yaw: nil, pitch: nil, altitude: nil, lat: nil, lon: nil,
                 focal_px: nil, focal_35mm: nil, image_width: nil, image_height: nil)
    @yaw = yaw
    @pitch = pitch
    @altitude = altitude
    @lat = lat
    @lon = lon
    @focal_px = focal_px
    @focal_35mm = focal_35mm
    @image_width = image_width
    @image_height = image_height
  end

  def any? = [ yaw, pitch, altitude, lat, lon ].any?(&:present?)

  # ── L'échelle déduite du vol ───────────────────────────────────────────
  # Un cliché nadir porte sa propre échelle : à `altitude` mètres, un capteur
  # de focale `f` couvre au sol une largeur proportionnelle. Deux écritures,
  # même géométrie :
  #   · focale en PIXELS (drone-dji:CalibratedFocalLength) → m/pixel = alt / f
  #   · focale équivalente 35 mm → le film 35 mm fait 36 mm de large
  #
  # Ne vaut QUE pour une prise à la verticale : en oblique, l'échelle change
  # d'un bord à l'autre de l'image et un nombre unique serait un mensonge.
  def metres_per_pixel
    return nil unless nadir? && altitude.to_f.positive?
    return altitude / focal_px if focal_px.to_f.positive?
    return nil unless focal_35mm.to_f.positive? && image_width.to_f.positive?
    (36.0 * altitude / focal_35mm) / image_width
  end

  # La largeur au sol de la PHOTO ENTIÈRE, en mètres.
  def ground_width_m
    mpp = metres_per_pixel
    return nil if mpp.nil? || image_width.to_f <= 0
    (image_width * mpp).round(2)
  end

  # La largeur au sol de ce que la SCÈNE montre — pas de la photo. Le fond est
  # posé en `preserveAspectRatio="meet"` (depuis le 2026-09-02 ; c'était `slice`
  # avant) : l'image est contenue EN ENTIER dans la scène, et le vide autour
  # est du terrain que la photo ne montre pas. Une photo 4:3 sur une scène 16:9
  # laisse donc des bandes à gauche et à droite, et la scène est PLUS LARGE que
  # la photo — de 33 % pour du 4:3. Confondre les deux emprises, c'est se
  # tromper d'échelle de tout le rapport de cadrage, ce qui est exactement le
  # genre d'erreur qui « ne tombe pas tout à fait juste » sans qu'on voie
  # pourquoi. La proposition d'échelle cale ensuite l'emprise géo, donc les
  # calques WalOnMap : elle doit suivre le cadrage réel, pas l'ancien.
  def scene_width_m(world_w, world_h)
    mpp = metres_per_pixel
    return nil if mpp.nil? || image_width.to_f <= 0 || image_height.to_f <= 0
    fit = [ world_w / image_width.to_f, world_h / image_height.to_f ].min
    (world_w / fit * mpp).round(2)
  end

  # La rotation à appliquer au fond pour remettre le nord en haut. Le gimbal
  # yaw est le CAP de la caméra : si elle regardait à 90° (est), le haut de
  # l'image est l'est, et il faut tourner de −90° pour redresser.
  def north_rotation
    return nil if yaw.blank?
    (-yaw % 360).round(1)
  end

  # Un cliché nadir (gimbal à −90°) se redresse par une simple rotation. Plus
  # l'objectif remonte vers l'horizon, plus la photo est une perspective : la
  # rotation ne la calera jamais vraiment, et on doit le dire au lieu de
  # laisser croire à un calage propre.
  def nadir? = pitch.present? && pitch <= -75

  def oblique? = pitch.present? && !nadir?

  # Le centre du cliché en Lambert 72, quand le GPS est présent ET en
  # Wallonie — ailleurs, WalOnMap n'a rien à offrir.
  def lambert
    return nil if lat.blank? || lon.blank?
    x, y = Lambert72.from_wgs84(lat: lat, lon: lon)
    Lambert72.in_wallonia?(x, y) ? { x: x, y: y } : nil
  end

  def to_h(world_w: Concept::WORLD_W, world_h: Concept::WORLD_H)
    { "yaw" => yaw, "pitch" => pitch, "altitude" => altitude, "lat" => lat, "lon" => lon,
      "north_rotation" => north_rotation, "nadir" => nadir?, "lambert" => lambert&.stringify_keys,
      "image_width" => image_width, "image_height" => image_height,
      "ground_width_m" => ground_width_m, "scene_width_m" => scene_width_m(world_w, world_h) }
        .compact
  end
end
