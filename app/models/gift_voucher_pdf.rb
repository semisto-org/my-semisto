require "hexapdf"

# 2026-12-09, LE BON-CADEAU ACADEMY À IMPRIMER OU À TRANSFÉRER.
# 2026-12-10 : visuel retravaillé à la demande de Michael.
#
# Une carte A5 paysage sur papier crème. À gauche, un panneau coloré montre une
# forêt comestible en strates (canopée, arbres fruitiers, arbustes, couvre-sol)
# et l'ornement de l'illustration choisie : une guirlande (fête), des fruits
# mûrs (anniversaire), des fleurs et un soleil (printemps). À droite, ce que le
# bon offre et à qui, le mot personnel, puis un « ticket » qui porte le code à
# taper à l'inscription et sa date d'échéance. EB Garamond donne la voix, Lato
# l'information, comme la facture (`SalesInvoicePdf`).
#
# Tout est posé à des places fixes (cadres HexaPDF), la taille du mot s'adapte
# à sa longueur : la carte tient toujours sur une seule page.
class GiftVoucherPdf
  PAGE_W = 595.0
  PAGE_H = 420.0
  PANEL_W = 214.0
  PAPER = "faf6ef"
  INK = "1d1a16"
  MUTED = "6e6355"
  TEXT_X = PANEL_W + 36
  TEXT_W = PAGE_W - TEXT_X - 36
  TICKET_H = 92.0
  TICKET_Y = 34.0

  # Une palette par illustration : fond du panneau, trois tons de feuillage
  # (du plus loin au plus proche), clair (motifs), accent (fruits, fleurs).
  PALETTES = {
    "fete" => { fond: "4f4a77", loin: "625d8c", milieu: "77729f", proche: "8f8ab4", clair: "efe9f6", accent: "f2a93b" },
    "anniversaire" => { fond: "9e1b1a", loin: "b0302c", milieu: "c24a42", proche: "d4675c", clair: "fbe9e6", accent: "f5b83d" },
    "printemps" => { fond: "2f5d33", loin: "3f7043", milieu: "538556", proche: "6c9c6a", clair: "eef3e4", accent: "f3c64a" }
  }.freeze

  def initialize(voucher)
    @voucher = voucher
    @palette = PALETTES.fetch(voucher.illustration, PALETTES["fete"])
  end

  def render
    @doc = HexaPDF::Document.new
    dir = FiscalYearAccountsPdf::FONT_DIR
    @doc.config["font.map"] = {
      "Lato" => { none: dir.join("lato-normal.ttf").to_s, bold: dir.join("lato-bold.ttf").to_s },
      "Garamond" => { none: dir.join("eb-garamond-500.ttf").to_s }
    }
    @page = @doc.pages.add([ 0, 0, PAGE_W, PAGE_H ])
    canvas = @page.canvas
    canvas.fill_color(PAPER).rectangle(0, 0, PAGE_W, PAGE_H).fill
    panel(canvas)
    content(canvas)
    io = StringIO.new
    @doc.write(io, validate: false)
    io.string
  end

  private

  # ── Le texte ──────────────────────────────────────────────────────────────

  def content(canvas)
    top = PAGE_H - 40
    top = place(canvas, caps(t("eyebrow")), top, font: [ "Lato", :bold ], size: 7.5, color: @palette[:fond], spacing: 1.6)
    canvas.fill_color(@palette[:accent]).rectangle(TEXT_X, top - 8, 28, 1.6).fill
    top -= 20
    name = clean(@voucher.kind.name)
    top = place(canvas, name, top, font: "Garamond", size: name.length > 24 ? 24 : 30, line: 1.05)
    top -= 4
    top = place(canvas, clean(t("for", name: recipient)), top, font: "Garamond", size: 17, color: INK)
    top -= 2
    top = place(canvas, t("places", count: @voucher.places), top, font: "Lato", size: 9.5, color: MUTED)

    if @voucher.message.present?
      top -= 18
      start = top
      available = top - (TICKET_Y + TICKET_H + 34)
      top = place(canvas, clean(@voucher.message), top, x: TEXT_X + 16, width: TEXT_W - 16, font: "Garamond",
                                                         size: message_size, line: 1.25, max_height: available)
      top -= 5
      top = place(canvas, clean(t("from", name: @voucher.buyer_name)), top, x: TEXT_X + 16, width: TEXT_W - 16, font: "Lato", size: 8.5, color: MUTED)
      canvas.fill_color(@palette[:accent]).rectangle(TEXT_X, top + 2, 2.4, start - top - 2).fill
    else
      top -= 14
      place(canvas, clean(t("from", name: @voucher.buyer_name)), top, font: "Lato", size: 8.5, color: MUTED)
    end

    ticket(canvas)
  end

  # Le ticket : un cadre en pointillés, une encoche de chaque côté, le code.
  def ticket(canvas)
    x = TEXT_X
    w = TEXT_W
    y = TICKET_Y
    canvas.fill_color("ffffff").rectangle(x, y, w, TICKET_H, radius: 8).fill
    canvas.save_graphics_state do
      canvas.stroke_color(@palette[:fond]).line_width(0.9).line_dash_pattern([ 3, 2.5 ])
      canvas.rectangle(x, y, w, TICKET_H, radius: 8).stroke
    end
    [ x, x + w ].each { |cx| canvas.fill_color(PAPER).circle(cx, y + TICKET_H / 2, 7).fill }

    inner = x + 22
    top = y + TICKET_H - 16
    top = place(canvas, caps(t("code_label")), top, x: inner, width: w - 44, font: [ "Lato", :bold ], size: 7, color: MUTED, spacing: 1.4)
    top -= 4
    top = place(canvas, @voucher.code, top, x: inner, width: w - 44, font: [ "Lato", :bold ], size: 21, color: @palette[:fond], spacing: 2.4)
    top -= 4
    validity = @voucher.expires_on ? t("validity", date: I18n.l(@voucher.expires_on, format: :long)) : t("validity_pending")
    place(canvas, "#{validity} #{t("how")}", top, x: inner, width: w - 44, font: "Lato", size: 7.5, color: MUTED, line: 1.35)
    canvas.font("Lato", variant: :bold, size: 7).fill_color(MUTED)
    canvas.text("semisto.org", at: [ PAGE_W - 36 - width_of("semisto.org", 7), 16 ])
  end

  # Pose un texte dans un cadre de largeur fixe sous `top` ; rend le nouveau bas.
  def place(canvas, text, top, x: TEXT_X, width: TEXT_W, font: "Lato", size: 10, color: INK, line: 1.2, spacing: 0, max_height: nil)
    family, variant = Array(font)
    style = { font: family, font_size: size, fill_color: color, line_spacing: line, character_spacing: spacing }
    style[:font_features] = {}
    style[:font] = [ family, { variant: variant } ] if variant
    box = @doc.layout.text_box(text, style: style)
    height = max_height || top
    frame = HexaPDF::Layout::Frame.new(x, top - height, width, height, context: @page)
    result = frame.fit(box)
    frame.draw(canvas, result)
    top - result.box.height
  end

  def message_size
    length = @voucher.message.to_s.length
    if length <= 90 then 15
    elsif length <= 180 then 13
    elsif length <= 320 then 11
    elsif length <= 460 then 9.5
    else 8.5
    end
  end

  def width_of(text, size)
    @doc.fonts.add("Lato", variant: :bold).decode_utf8(text).sum { _1.width } * size / 1000.0
  end

  def recipient = @voucher.recipient_name.presence || @voucher.holder_name

  # ── Le panneau illustré ───────────────────────────────────────────────────

  def panel(canvas)
    p = @palette
    canvas.fill_color(p[:fond]).rectangle(0, 0, PANEL_W, PAGE_H).fill

    canvas.save_graphics_state do
      canvas.rectangle(0, 0, PANEL_W, PAGE_H).clip_path.end_path
      illustration(canvas)
    end

    canvas.font("Garamond", size: 19).fill_color(p[:clair])
    canvas.text("Semisto Academy", at: [ 22, 22 ])
  end

  def illustration(canvas)
    case @voucher.illustration
    when "printemps" then soleil(canvas)
    when "anniversaire" then etoiles(canvas, [ [ 40, 360 ], [ 170, 330 ], [ 120, 385 ], [ 70, 300 ], [ 185, 260 ] ])
    else guirlande(canvas)
    end

    foret(canvas)
    fruits(canvas) if @voucher.illustration == "anniversaire"
    fleurs(canvas) if @voucher.illustration == "printemps"
  end

  # La forêt comestible en strates, du fond vers l'avant.
  def foret(canvas)
    p = @palette
    # Canopée lointaine.
    [ [ 20, 175, 40 ], [ 78, 190, 46 ], [ 140, 182, 42 ], [ 195, 170, 38 ] ].each do |x, y, r|
      tronc(canvas, x, 60, y - r * 0.6, p[:loin], 5)
      canvas.fill_color(p[:loin]).circle(x, y, r).fill
      canvas.fill_color(p[:loin]).circle(x - r * 0.55, y - r * 0.35, r * 0.7).fill
    end
    # Arbres fruitiers.
    [ [ 50, 140, 30 ], [ 118, 148, 33 ], [ 180, 132, 27 ] ].each do |x, y, r|
      tronc(canvas, x, 55, y - r * 0.5, p[:milieu], 4)
      canvas.fill_color(p[:milieu]).circle(x, y, r).fill
      canvas.fill_color(p[:milieu]).circle(x + r * 0.6, y - r * 0.3, r * 0.65).fill
    end
    # Arbustes.
    [ [ 15, 92, 20 ], [ 62, 86, 18 ], [ 100, 95, 22 ], [ 150, 88, 19 ], [ 200, 94, 21 ] ].each do |x, y, r|
      canvas.fill_color(p[:proche]).circle(x, y, r).fill
    end
    # Couvre-sol et terre.
    canvas.fill_color(p[:fond]).rectangle(0, 0, PANEL_W, 62).fill
    canvas.fill_color(p[:proche])
    0.step(PANEL_W, 14) { |x| canvas.circle(x, 64, 9).fill }
    canvas.fill_color(p[:fond]).rectangle(0, 0, PANEL_W, 58).fill
    canvas.stroke_color(p[:clair]).line_width(0.6).line(22, 46, PANEL_W - 22, 46).stroke
  end

  def tronc(canvas, x, bottom, top, color, w)
    canvas.fill_color(color).rectangle(x - w / 2.0, bottom, w, top - bottom).fill
  end

  # Fête : une guirlande de fanions et de feuilles en travers du ciel.
  def guirlande(canvas)
    p = @palette
    canvas.stroke_color(p[:clair]).line_width(0.9)
    canvas.move_to(-4, 370).curve_to(PANEL_W + 4, 360, p1: [ 70, 315 ], p2: [ 150, 312 ]).stroke
    9.times do |i|
      t = (i + 0.5) / 9.0
      x = bezier(-4, 70, 150, PANEL_W + 4, t)
      y = bezier(370, 315, 312, 360, t)
      color = i.even? ? p[:accent] : p[:clair]
      canvas.fill_color(color).polygon(x - 7, y, x + 7, y, x, y - 15).fill
    end
    etoiles(canvas, [ [ 36, 290 ], [ 170, 285 ], [ 105, 395 ], [ 190, 400 ] ])
  end

  # Anniversaire : des fruits mûrs dans les arbres fruitiers.
  def fruits(canvas)
    [ [ 40, 135 ], [ 58, 150 ], [ 110, 140 ], [ 128, 158 ], [ 186, 128 ], [ 172, 142 ], [ 75, 185 ], [ 150, 190 ] ].each do |x, y|
      canvas.fill_color(@palette[:accent]).circle(x, y, 4.5).fill
      canvas.fill_color(@palette[:clair]).circle(x - 1.3, y + 1.3, 1.2).fill
    end
  end

  # Printemps : un soleil qui se lève derrière la canopée.
  def soleil(canvas)
    p = @palette
    canvas.fill_color(p[:accent]).circle(150, 300, 30).fill
    canvas.stroke_color(p[:accent]).line_width(1.4)
    12.times do |i|
      a = i * Math::PI / 6
      canvas.line(150 + 38 * Math.cos(a), 300 + 38 * Math.sin(a), 150 + 48 * Math.cos(a), 300 + 48 * Math.sin(a)).stroke
    end
    etoiles(canvas, [ [ 40, 370 ], [ 70, 320 ] ])
  end

  def fleurs(canvas)
    [ [ 20, 100 ], [ 66, 92 ], [ 104, 104 ], [ 152, 95 ], [ 196, 102 ], [ 40, 70 ], [ 128, 72 ], [ 178, 68 ] ].each do |x, y|
      5.times do |i|
        a = i * 2 * Math::PI / 5
        canvas.fill_color(@palette[:clair]).circle(x + 3.6 * Math.cos(a), y + 3.6 * Math.sin(a), 2.6).fill
      end
      canvas.fill_color(@palette[:accent]).circle(x, y, 2).fill
    end
  end

  def etoiles(canvas, points)
    canvas.stroke_color(@palette[:clair]).line_width(0.9)
    points.each do |x, y|
      canvas.line(x - 4, y, x + 4, y).stroke
      canvas.line(x, y - 4, x, y + 4).stroke
    end
  end

  def bezier(a, b, c, d, t) = ((1 - t)**3 * a) + (3 * (1 - t)**2 * t * b) + (3 * (1 - t) * t**2 * c) + (t**3 * d)

  def caps(text) = clean(text.to_s.upcase)
  def t(key, **args) = clean(I18n.t("gift_vouchers.pdf.#{key}", **args))
  def clean(text) = FiscalYearAccountsPdf.allocate.send(:clean, text)
end
