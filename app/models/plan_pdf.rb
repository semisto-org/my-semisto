require "hexapdf"

# 7b.4-V1.x T10 (ISC-535, PRD §6.14) — le plan en PDF, **à l'échelle**.
#
# Dessiné en VECTORIEL, pas rasterisé : un plan de jardin se mesure à la règle
# sur le papier, et « à l'échelle » n'est pas une figure de style. On choisit
# donc une échelle NORMALISÉE (1:100, 1:200, 1:250…) — jamais un « ça rentre »
# arbitraire — et le cartouche la porte, avec le projet, la date et la version.
#
# Sans scène calée, aucun PDF : on ne fabrique pas un plan dont l'échelle serait
# inventée (l'écran renvoie l'alerte Échelle, comme partout ailleurs).
class PlanPdf
  # Les dénominateurs d'échelle admis, du plus fin au plus large. On prend le
  # premier qui fait tenir la scène dans le cadre.
  SCALES = [ 50, 100, 200, 250, 500, 1000, 2000 ].freeze

  # A3 paysage, en points PostScript (1 pt = 1/72").
  PAGE_W = 1191.0
  PAGE_H = 842.0
  MARGIN = 40.0
  CARTOUCHE_H = 90.0

  def initialize(design:, concept:, patch_recordings:, marker_recordings: [], version_label: nil)
    @design = design
    @concept = concept
    @patches = patch_recordings
    @markers = marker_recordings
    @version_label = version_label
  end

  def available? = @concept.calibrated?

  # Le dénominateur retenu (le 200 de « 1:200 »).
  def scale_denominator
    @scale_denominator ||= SCALES.find { |d| fits?(d) } || SCALES.last
  end

  def render
    raise ArgumentError, "scène non calée" unless available?

    doc = HexaPDF::Document.new
    page = doc.pages.add([ 0, 0, PAGE_W, PAGE_H ])
    canvas = page.canvas

    draw_frame(canvas)
    draw_patches(canvas)
    draw_markers(canvas)
    draw_scale_bar(canvas)
    draw_title_block(canvas)

    io = StringIO.new
    doc.write(io, validate: false)
    io.string
  end

  private

  # Zone de dessin : la page moins les marges et le cartouche.
  def frame_w = PAGE_W - 2 * MARGIN
  def frame_h = PAGE_H - 2 * MARGIN - CARTOUCHE_H
  def frame_y = MARGIN + CARTOUCHE_H

  # Points par mètre à une échelle donnée : 1 m réel = 1/d m papier = 72/(0,0254·d) pt.
  def points_per_meter(denominator) = 72.0 / (denominator * 0.0254)

  def fits?(denominator)
    ppm = points_per_meter(denominator)
    @concept.width_m.to_f * ppm <= frame_w && @concept.height_m.to_f * ppm <= frame_h
  end

  def ppm = points_per_meter(scale_denominator)
  def plan_w = @concept.width_m.to_f * ppm
  def plan_h = @concept.height_m.to_f * ppm
  def origin_x = MARGIN + (frame_w - plan_w) / 2
  def origin_y = frame_y + (frame_h - plan_h) / 2

  # Coordonnées normalisées (0..1, origine EN HAUT) → points PDF (origine EN BAS).
  def point(x, y) = [ origin_x + x.to_f * plan_w, origin_y + (1 - y.to_f) * plan_h ]

  def draw_frame(canvas)
    canvas.stroke_color(0.8, 0.8, 0.8).line_width(0.5)
    canvas.rectangle(origin_x, origin_y, plan_w, plan_h).stroke
  end

  def draw_patches(canvas)
    @patches.each do |recording|
      patch = recording.recordable
      points = Array(patch.vertices).map { |v| point(v[0], v[1]) }
      next if points.size < 3

      rgb = hex_to_rgb(patch.color)
      canvas.fill_color(*rgb).opacity(fill_alpha: 0.15)
      canvas.polygon(*points.flatten).fill
      canvas.opacity(fill_alpha: 1.0).stroke_color(*rgb).line_width(1.2)
      canvas.polygon(*points.flatten).stroke

      center = centroid(points)
      canvas.fill_color(0.2, 0.2, 0.2).font("Helvetica", size: 9)
      canvas.text(safe(patch.name), at: [ center[0] - patch.name.to_s.length * 2.2, center[1] ])
    end
  end

  # LE NUMÉRO EST L'IDENTITÉ D'UN PLANT — et sur papier, on ne survole pas.
  #
  # À l'écran, chaque plant porte son numéro écrit dans sa pastille ; c'est par
  # lui qu'on le retrouve sur le terrain (souvent une étiquette au pied de
  # l'arbre) et qu'on en parle au suivi de vie. Le PDF, lui, ne posait qu'un
  # point de 2 pt : cent quatre plants strictement identiques sur le document
  # qu'on emmène planter. Le numéro y est donc écrit, comme à l'écran.
  MARKER_R = 3.6
  def draw_markers(canvas)
    @markers.each do |recording|
      marker = recording.recordable
      x, y = point(marker.x, marker.y)
      draw_crown(canvas, marker, x, y)
      canvas.fill_color(0.12, 0.42, 0.27).circle(x, y, MARKER_R).fill
      next if marker.number.blank?
      label = marker.number.to_s
      # Centré à l'œil : HexaPDF ne mesure pas la chaîne ici, et une demi-largeur
      # de chiffre à cette taille vaut ~1,3 pt.
      canvas.fill_color(1, 1, 1).font("Helvetica", size: 4.6, variant: :bold)
      canvas.text(label, at: [ x - label.length * 1.3, y - 1.6 ])
    end
  end

  # #1324 — LE HOUPPIER ATTENDU, SUR LE DOCUMENT QUI VA AU CHANTIER. C'est ici
  # qu'il sert le plus : sur le papier à l'échelle, on VOIT où les couronnes se
  # toucheront, avant d'avoir planté. Le rayon est celui de l'écran, converti par
  # l'échelle du document (`ppm`) plutôt que par celle de la scène — le PDF ne
  # s'imprime jamais sans être calé (`available?`), donc la règle « pas d'échelle,
  # pas de cercle » n'a ici qu'une seule branche : pas de valeur, pas de cercle.
  def draw_crown(canvas, marker, x, y)
    return unless marker.diameter_cm.to_i.positive?
    radius = (marker.diameter_cm / 100.0 / 2.0) * ppm
    # Sous le demi-point, le cercle n'est plus qu'une tache sur le disque du
    # plant : on ne dessine pas un houppier qu'on ne pourrait pas mesurer.
    return if radius < 0.5

    canvas.fill_color(0.12, 0.42, 0.27).opacity(fill_alpha: 0.15)
    canvas.circle(x, y, radius).fill
    canvas.opacity(fill_alpha: 1.0).stroke_color(0.12, 0.42, 0.27).line_width(0.6)
    canvas.circle(x, y, radius).stroke
  end

  # Ce qu'il y a dans le plan, espèce par espèce : sans elle, un numéro sur le
  # papier ne mène nulle part.
  def plant_legend
    @plant_legend ||= @markers.filter_map { |r| r.recordable.palette_item }
                              .group_by(&:display_name)
                              .map { |name, items| [ name, items.size ] }
                              .sort_by { |name, count| [ -count, name.to_s ] }
  end

  # La barre d'échelle : la preuve visuelle qu'on peut mesurer. Sa longueur est
  # un nombre rond de mètres, pas « ce qui restait ».
  def draw_scale_bar(canvas)
    metres = [ 20, 10, 5, 2, 1 ].find { |m| m * ppm <= plan_w / 3 } || 1
    length = metres * ppm
    x = origin_x
    y = origin_y - 18

    canvas.stroke_color(0.2, 0.2, 0.2).line_width(1)
    canvas.line(x, y, x + length, y).stroke
    canvas.line(x, y - 3, x, y + 3).stroke
    canvas.line(x + length, y - 3, x + length, y + 3).stroke
    canvas.fill_color(0.2, 0.2, 0.2).font("Helvetica", size: 8)
    canvas.text("#{metres} m", at: [ x + length + 6, y - 3 ])
  end

  def draw_title_block(canvas)
    x = MARGIN
    y = MARGIN
    canvas.stroke_color(0.6, 0.6, 0.6).line_width(0.8)
    canvas.rectangle(x, y, frame_w, CARTOUCHE_H - 10).stroke

    canvas.fill_color(0.1, 0.1, 0.1).font("Helvetica", size: 16, variant: :bold)
    canvas.text(safe(@design.name), at: [ x + 14, y + CARTOUCHE_H - 42 ])

    canvas.font("Helvetica", size: 9).fill_color(0.35, 0.35, 0.35)
    rows = [
      I18n.t("conceptio.plan_pdf.scale", denominator: scale_denominator),
      I18n.t("conceptio.plan_pdf.area", area: ActiveSupport::NumberHelper.number_to_rounded(@concept.width_m.to_f * @concept.height_m.to_f, precision: 0)),
      I18n.t("conceptio.plan_pdf.printed_on", date: I18n.l(Date.current, format: :long)),
      @version_label.presence
    ].compact
    rows.each_with_index do |row, i|
      canvas.text(safe(row), at: [ x + 14, y + CARTOUCHE_H - 60 - i * 12 ])
    end

    # La légende des calques, à droite du cartouche.
    canvas.font("Helvetica", size: 9)
    @patches.first(6).each_with_index do |recording, i|
      patch = recording.recordable
      ly = y + CARTOUCHE_H - 30 - i * 11
      canvas.fill_color(*hex_to_rgb(patch.color))
      canvas.rectangle(x + frame_w - 220, ly, 8, 8).fill
      canvas.fill_color(0.35, 0.35, 0.35)
      canvas.text(safe(patch.name), at: [ x + frame_w - 206, ly ])
    end

    # Et ce qu'on plante. Un plan de plantation sans sa liste d'espèces laisse le
    # chantier deviner ce que sont les points numérotés.
    return if plant_legend.empty?
    canvas.fill_color(0.35, 0.35, 0.35).font("Helvetica", size: 9, variant: :bold)
    canvas.text(safe(I18n.t("conceptio.plan_pdf.plants_legend")), at: [ x + frame_w - 470, y + CARTOUCHE_H - 19 ])
    canvas.font("Helvetica", size: 8)
    plant_legend.first(6).each_with_index do |(name, count), i|
      canvas.text(safe("#{name} (#{count})"), at: [ x + frame_w - 470, y + CARTOUCHE_H - 32 - i * 10 ])
    end
    remainder = plant_legend.size - 6
    return unless remainder.positive?
    canvas.text(safe(I18n.t("conceptio.plan_pdf.plants_more", count: remainder)),
                at: [ x + frame_w - 470, y + CARTOUCHE_H - 32 - 6 * 10 ])
  end

  # UN PLAN NE REFUSE PAS DE S'IMPRIMER POUR UN SIGNE DE PONCTUATION.
  #
  # HexaPDF dessine avec les fontes Type1 standard, dont le jeu de glyphes est
  # plus étroit que Windows-1252 : trois caractères courants le font ÉCHOUER —
  # l'espace insécable (que tout clavier français pose avant « : », « ; »,
  # « ! », « » »), le point médian et la flèche. Un nom de patch tapé « Coteau :
  # sud » sur un Mac suffisait donc à rendre le PDF impossible à produire, au
  # moment précis où on l'emmène sur le chantier. On remplace, on ne casse pas.
  SUBSTITUTIONS = { " " => " ", " " => " ", "·" => "-", "→" => "->", "←" => "<-" }.freeze

  def safe(text)
    SUBSTITUTIONS.reduce(text.to_s) { |acc, (from, to)| acc.gsub(from, to) }
                 .encode("Windows-1252", invalid: :replace, undef: :replace, replace: "?")
                 .encode("UTF-8")
  end

  def centroid(points)
    [ points.sum { |p| p[0] } / points.size, points.sum { |p| p[1] } / points.size ]
  end

  def hex_to_rgb(hex)
    value = hex.to_s.delete("#")
    return [ 0.4, 0.4, 0.4 ] unless value.length == 6
    value.scan(/../).map { |c| c.to_i(16) / 255.0 }
  end
end
