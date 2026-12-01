# 7b.4-V1 T8b (ISC-500) — les courbes de niveau GÉNÉRÉES du MNT : marching
# squares pur Ruby sur la grille d'altitudes cachée. Déterministe (la probe
# l'exige), coordonnées normalisées 0..1 sur la scène, courbes maîtresses
# toutes les 5 équidistances.
class ContourGenerator
  Contour = Data.define(:level, :points, :major)

  # `grid` : lignes × colonnes d'altitudes (Float), ligne 0 = haut de scène.
  # `equidistance` : 1 / 2.5 / 5 (m). Retourne des segments de courbes —
  # chaque Contour est une polyligne [[x, y], …] normalisée.
  def self.generate(grid, equidistance:)
    rows = grid.size
    cols = grid.first&.size.to_i
    return [] if rows < 2 || cols < 2

    min = grid.flatten.min
    max = grid.flatten.max
    first_level = (min / equidistance).ceil * equidistance
    contours = []
    level = first_level
    while level <= max
      segments = segments_for(grid, level, rows, cols)
      chain(segments).each do |points|
        next if points.size < 2
        major = (level / equidistance).round % 5 == 0
        contours << Contour.new(level: level.round(2), points: points, major: major)
      end
      level += equidistance
    end
    contours
  end

  # Marching squares : pour chaque cellule, les points d'intersection du niveau
  # sur les arêtes, en coordonnées normalisées (colonne/ligne → x/y 0..1).
  def self.segments_for(grid, level, rows, cols)
    segments = []
    (0...rows - 1).each do |r|
      (0...cols - 1).each do |c|
        tl = grid[r][c]
        tr = grid[r][c + 1]
        br = grid[r + 1][c + 1]
        bl = grid[r + 1][c]
        idx = 0
        idx |= 1 if tl >= level
        idx |= 2 if tr >= level
        idx |= 4 if br >= level
        idx |= 8 if bl >= level
        next if idx.zero? || idx == 15

        top    = -> { [ c + frac(tl, tr, level), r.to_f ] }
        right  = -> { [ (c + 1).to_f, r + frac(tr, br, level) ] }
        bottom = -> { [ c + frac(bl, br, level), (r + 1).to_f ] }
        left   = -> { [ c.to_f, r + frac(tl, bl, level) ] }

        edges = case idx
        when 1, 14 then [ left, top ]
        when 2, 13 then [ top, right ]
        when 3, 12 then [ left, right ]
        when 4, 11 then [ right, bottom ]
        when 6, 9  then [ top, bottom ]
        when 7, 8  then [ left, bottom ]
        when 5 then [ [ left, top ], [ right, bottom ] ]
        when 10 then [ [ top, right ], [ left, bottom ] ]
        end

        if idx == 5 || idx == 10
          edges.each { |a, b| segments << [ a.call, b.call ] }
        else
          segments << [ edges[0].call, edges[1].call ]
        end
      end
    end
    normalize(segments, rows, cols)
  end

  def self.frac(a, b, level)
    return 0.5 if (b - a).abs < 1e-9
    ((level - a) / (b - a)).clamp(0.0, 1.0)
  end

  def self.normalize(segments, rows, cols)
    segments.map do |seg|
      seg.map { |x, y| [ (x / (cols - 1)).round(4), (y / (rows - 1)).round(4) ] }
    end
  end

  # Chaîne les segments en polylignes (les bouts qui se touchent fusionnent).
  def self.chain(segments)
    pool = segments.map { |s| s.dup }
    polylines = []
    until pool.empty?
      line = pool.shift
      changed = true
      while changed
        changed = false
        pool.each_with_index do |seg, i|
          if close?(line.last, seg.first) then line.concat(seg[1..]); pool.delete_at(i); changed = true; break
          elsif close?(line.last, seg.last) then line.concat(seg[0..-2].reverse); pool.delete_at(i); changed = true; break
          elsif close?(line.first, seg.last) then line.prepend(*seg[0..-2]); pool.delete_at(i); changed = true; break
          elsif close?(line.first, seg.first) then line.prepend(*seg[1..].reverse); pool.delete_at(i); changed = true; break
          end
        end
      end
      polylines << line
    end
    polylines
  end

  def self.close?(a, b)
    (a[0] - b[0]).abs < 0.0005 && (a[1] - b[1]).abs < 0.0005
  end
end
