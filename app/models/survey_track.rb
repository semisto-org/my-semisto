# #752 — L'ARPENTAGE : la marche du designer sur le terrain, rendue en traits
# de la scène. Entrée, une suite de points GPS bruts {lat, lon, accuracy, at} ;
# sortie, les `strokes` d'un `SketchLayer` de genre `track`.
#
# La chaîne, dans cet ordre, et chaque étape existe pour une raison mesurable :
#
#   1. TRI — un point sans coordonnées, hors Wallonie, ou dont le GPS avoue
#      plus de 20 m d'incertitude, est écarté. Sous couvert d'arbres, un
#      smartphone rend régulièrement des points à 50-80 m : les dessiner
#      produit une étoile de bruit autour du vrai chemin.
#   2. LAMBERT — conversion EXACTE (`Concept#scene_point_from_wgs84`). Les
#      coefficients affines de `GeoAffine` servent l'écran, jamais la base.
#   3. DÉCOUPE — un arpentage n'est pas forcément d'un seul tenant. Safari coupe
#      la géolocalisation quand la PWA passe en arrière-plan ; au retour, le
#      point suivant peut être à cent mètres et à trois minutes. Relier les deux
#      tracerait une ligne droite à travers le jardin — un trait FAUX, pire
#      qu'un trou. On coupe donc sur le temps, sur le saut, et sur la sortie de
#      l'emprise. Le trou se voit, et il ne ment pas.
#   4. SIMPLIFICATION — Douglas-Peucker à 1 m, EN MÈTRES Lambert (la tolérance
#      d'un arpentage se pense au sol, pas en fractions de scène). Une marche
#      d'un quart d'heure fait ~900 points pour une trentaine de sommets utiles.
#   5. SCÈNE — fractions 0..1, arrondies à 4 décimales comme le crayon.
#
# Douglas-Peucker est écrit ici, en douze lignes, plutôt qu'importé : la
# dépendance JS n'a pas lieu d'être (l'algorithme tourne au serveur) et le
# projet est en importmap, sans bundler.
class SurveyTrack
  # Le GPS d'un smartphone grand public annonce 3 à 5 m à ciel ouvert. 20 m
  # laisse passer le sous-bois clair et coupe le bruit franc. Seuil de départ,
  # à réviser après le premier vrai arpentage — il vit ici, en un seul endroit.
  MAX_ACCURACY_M = 20.0
  # Un chemin naturel se lit au mètre : en deçà, on garde du tremblement de GPS.
  SIMPLIFY_TOLERANCE_M = 1.0
  # Moins que ça n'est pas une marche : c'est un bouton touché par erreur.
  MIN_POINTS = 10
  # Au-delà, le fil du temps est rompu (écran verrouillé, app en arrière-plan).
  GAP_SECONDS = 30
  # Une foulée fait ~1 m ; 100 m entre deux points, c'est un saut, pas un pas.
  MAX_JUMP_M = 100.0
  MIN_SEGMENT_POINTS = 2
  # Un bleu franc : le tracé doit se lire par-dessus une ortho verte. Pris au
  # nuancier du crayon (`SketchLayer::INKS`) — un arpentage reste un croquis.
  INK = "#2a6fdb"
  SIZE = 4.0
  # Le crayon enregistre une pression par point ; un pied n'en a pas. 0,5 est
  # la valeur neutre que le rendu client lit déjà comme « pas de stylet ».
  PRESSURE = 0.5

  Result = Data.define(:strokes, :kept, :dropped, :length_m)

  # nil quand il n'y a pas d'arpentage à garder — l'appelant le dit à l'écran
  # et ne crée aucun calque.
  def self.build(concept:, points:) = new(concept, points).build

  def initialize(concept, points)
    @concept = concept
    @points = Array(points)
  end

  def build
    fixes = accepted_fixes
    return nil if fixes.size < MIN_POINTS

    runs = segments(fixes).map { |run| self.class.simplify(run, SIMPLIFY_TOLERANCE_M) }
                          .select { |run| run.size >= MIN_SEGMENT_POINTS }
    return nil if runs.empty?

    Result.new(strokes: runs.map { |run| stroke_for(run) }, kept: fixes.size,
               dropped: @points.size - fixes.size, length_m: total_length(runs).round(1))
  end

  # Douglas-Peucker sur des points métriques [x, y, t]. Public : le test le
  # sonde seul, et c'est un algorithme, pas un détail de cette classe.
  def self.simplify(run, tolerance)
    return run if run.size <= 2
    first = run.first
    last = run.last
    index, worst = 0, 0.0
    (1...run.size - 1).each do |i|
      d = perpendicular_distance(run[i], first, last)
      index, worst = i, d if d > worst
    end
    return [ first, last ] if worst <= tolerance
    simplify(run[0..index], tolerance)[0..-2] + simplify(run[index..], tolerance)
  end

  def self.perpendicular_distance(point, from, to)
    dx = to[0] - from[0]
    dy = to[1] - from[1]
    len2 = dx * dx + dy * dy
    return Math.hypot(point[0] - from[0], point[1] - from[1]) if len2.zero?
    t = ((point[0] - from[0]) * dx + (point[1] - from[1]) * dy) / len2
    t = t.clamp(0.0, 1.0)
    Math.hypot(from[0] + t * dx - point[0], from[1] + t * dy - point[1])
  end

  private

  # [x_lambert, y_lambert, t_seconds] pour les points qu'on garde.
  def accepted_fixes
    @points.filter_map do |raw|
      p = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw
      next unless p.is_a?(Hash)
      lat = numeric(p["lat"] || p[:lat])
      lon = numeric(p["lon"] || p[:lon])
      next unless lat && lon && lat.abs <= 90 && lon.abs <= 180
      accuracy = numeric(p["accuracy"] || p[:accuracy])
      next if accuracy && accuracy > MAX_ACCURACY_M
      x, y = Lambert72.from_wgs84(lat: lat, lon: lon)
      next unless Lambert72.in_wallonia?(x, y)
      [ x, y, seconds(p["at"] || p[:at]) ]
    end
  end

  # Les runs continus : ni trou de temps, ni saut d'espace, ni sortie d'emprise.
  def segments(fixes)
    runs = []
    current = []
    fixes.each do |fix|
      unless in_scene?(fix)
        runs << current if current.size >= MIN_SEGMENT_POINTS
        current = []
        next
      end
      if current.any? && broken?(current.last, fix)
        runs << current if current.size >= MIN_SEGMENT_POINTS
        current = []
      end
      current << fix
    end
    runs << current if current.size >= MIN_SEGMENT_POINTS
    runs
  end

  def broken?(previous, fix)
    gap = fix[2] && previous[2] ? fix[2] - previous[2] : 0
    gap > GAP_SECONDS || Math.hypot(fix[0] - previous[0], fix[1] - previous[1]) > MAX_JUMP_M
  end

  def in_scene?(fix)
    sx, sy = @concept.scene_point_from_lambert(fix[0], fix[1])
    sx.between?(0, 1) && sy.between?(0, 1)
  end

  def stroke_for(run)
    { "tool" => "pen", "color" => INK, "size" => SIZE,
      "points" => run.map { |fix| scene_point(fix) } }
  end

  def scene_point(fix)
    sx, sy = @concept.scene_point_from_lambert(fix[0], fix[1])
    [ sx.clamp(0.0, 1.0).round(4), sy.clamp(0.0, 1.0).round(4), PRESSURE ]
  end

  # La longueur marchée, en mètres Lambert — ce qu'on annonce au retour.
  def total_length(runs)
    runs.sum do |run|
      run.each_cons(2).sum { |a, b| Math.hypot(b[0] - a[0], b[1] - a[1]) }
    end
  end

  def numeric(value)
    return nil unless value.is_a?(Numeric) || (value.is_a?(String) && value.match?(/\A-?\d+(\.\d+)?\z/))
    Float(value)
  end

  # `Date.now()` du navigateur : des millisecondes epoch. Un horodatage absent
  # ne casse rien — la découpe se rabat alors sur la seule distance.
  def seconds(value)
    ms = numeric(value)
    ms && ms / 1000.0
  end
end
