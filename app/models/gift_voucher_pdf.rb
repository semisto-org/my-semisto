require "hexapdf"

# 2026-12-09, LE BON-CADEAU ACADEMY À IMPRIMER OU À TRANSFÉRER.
#
# Une carte A5 paysage. À gauche, un panneau coloré porte l'illustration que
# l'acheteur·euse a choisie (fête, anniversaire, printemps), dessinée au trait
# en formes simples : une guirlande de feuilles, des fruits sur une branche,
# une pousse et ses fleurs. À droite, ce que le bon offre, à qui, le mot
# personnel, le code à taper à l'inscription et sa date d'échéance. EB Garamond
# donne la voix, Lato l'information, comme la facture (`SalesInvoicePdf`).
class GiftVoucherPdf
  INK = "1d1a16"
  MUTED = "6e6355"
  RULE = "d9d2c7"
  PAGE_W = 595.0
  PAGE_H = 420.0
  PANEL_W = 205.0
  # Une palette par illustration : fond du panneau, motif, accent.
  PALETTES = {
    "fete" => { fond: "5b5781", motif: "efe9f6", accent: "ef9b0d" },
    "anniversaire" => { fond: "b01a19", motif: "fbe9e6", accent: "ef9b0d" },
    "printemps" => { fond: "2f6334", motif: "eef3e4", accent: "6d7a00" }
  }.freeze

  def initialize(voucher)
    @voucher = voucher
    @palette = PALETTES.fetch(voucher.illustration, PALETTES["fete"])
  end

  def render
    composer = HexaPDF::Composer.new(page_size: [ 0, 0, PAGE_W, PAGE_H ], margin: [ 34, 34, 30, PANEL_W + 30 ])
    dir = FiscalYearAccountsPdf::FONT_DIR
    composer.document.config["font.map"] = {
      "Lato" => { none: dir.join("lato-normal.ttf").to_s, bold: dir.join("lato-bold.ttf").to_s },
      "Garamond" => { none: dir.join("eb-garamond-500.ttf").to_s }
    }
    define_styles(composer)
    panel(composer.document.pages.first.canvas(type: :underlay))
    body(composer)
    io = StringIO.new
    composer.document.write(io, validate: false)
    io.string
  end

  private

  def define_styles(composer)
    bold = [ "Lato", { variant: :bold } ]
    composer.style(:base, font: "Lato", font_size: 9.5, line_spacing: 1.3, fill_color: INK)
    composer.style(:eyebrow, font: bold, font_size: 8, character_spacing: 1.2, fill_color: MUTED, margin: [ 0, 0, 4 ])
    composer.style(:title, font: "Garamond", font_size: 26, line_spacing: 1.05, margin: [ 0, 0, 6 ])
    composer.style(:lead, font: "Lato", font_size: 11, margin: [ 0, 0, 10 ])
    composer.style(:message, font: "Garamond", font_size: 13, line_spacing: 1.25, fill_color: INK, margin: [ 4, 0, 12 ])
    composer.style(:label, font: bold, font_size: 7.5, character_spacing: 1, fill_color: MUTED, margin: [ 6, 0, 2 ])
    composer.style(:code, font: bold, font_size: 18, character_spacing: 2, fill_color: @palette[:fond], margin: [ 0, 0, 2 ])
    composer.style(:small, font: "Lato", font_size: 8.5, fill_color: MUTED, line_spacing: 1.35)
  end

  def body(composer)
    composer.text(caps(t("eyebrow")), style: :eyebrow)
    composer.text(clean(@voucher.kind.name), style: :title)
    composer.text(t("places", count: @voucher.places, name: @voucher.holder_name.presence || @voucher.recipient_name), style: :lead)
    composer.text(clean("« #{@voucher.message} »"), style: :message) if @voucher.message.present?
    composer.text(clean(t("from", name: @voucher.buyer_name)), style: :small) if @voucher.message.present? || !@voucher.to_buyer?
    composer.text(caps(t("code_label")), style: :label)
    composer.text(@voucher.code, style: :code)
    composer.text(t("validity", date: @voucher.expires_on ? I18n.l(@voucher.expires_on, format: :long) : "-"), style: :small)
    composer.text(t("how"), style: :small)
  end

  # Le panneau de gauche et son illustration.
  def panel(canvas)
    canvas.fill_color(@palette[:fond]).rectangle(0, 0, PANEL_W, PAGE_H).fill
    case @voucher.illustration
    when "anniversaire" then branche_fruitee(canvas)
    when "printemps" then pousse(canvas)
    else guirlande(canvas)
    end
    canvas.font("Garamond", size: 20).fill_color(@palette[:motif])
    canvas.text("Semisto Academy", at: [ 24, 30 ])
  end

  # Fête : une guirlande de feuilles qui descend en courbe, quelques étoiles.
  def guirlande(canvas)
    canvas.stroke_color(@palette[:motif]).line_width(1.2)
    canvas.move_to(0, 330).curve_to(PANEL_W, 300, p1: [ 70, 270 ], p2: [ 140, 270 ]).stroke
    10.times do |i|
      x = 12 + i * 20
      y = 330 - 34 * Math.sin(Math::PI * i / 9.0) - (i * 3)
      feuille(canvas, x, y, 13, 6, (i.even? ? 30 : -30), i % 3 == 0 ? @palette[:accent] : @palette[:motif])
    end
    [ [ 40, 220 ], [ 150, 200 ], [ 95, 150 ], [ 160, 110 ], [ 35, 100 ] ].each { |x, y| etoile(canvas, x, y, 5) }
  end

  # Anniversaire : une branche et ses fruits ronds.
  def branche_fruitee(canvas)
    canvas.stroke_color(@palette[:motif]).line_width(2)
    canvas.move_to(-5, 250).curve_to(PANEL_W + 5, 330, p1: [ 60, 300 ], p2: [ 130, 260 ]).stroke
    [ [ 40, 270, 25 ], [ 80, 285, -20 ], [ 120, 283, 35 ], [ 160, 300, -25 ] ].each do |x, y, a|
      feuille(canvas, x, y + 14, 16, 7, a, @palette[:motif])
    end
    [ [ 55, 255 ], [ 105, 262 ], [ 145, 272 ] ].each do |x, y|
      canvas.stroke_color(@palette[:motif]).line_width(1).line(x, y + 12, x, y + 4).stroke
      canvas.fill_color(@palette[:accent]).circle(x, y - 4, 9).fill
    end
    [ [ 50, 170 ], [ 150, 150 ], [ 100, 110 ] ].each { |x, y| etoile(canvas, x, y, 4) }
  end

  # Printemps : une pousse qui sort de la terre, deux fleurs.
  def pousse(canvas)
    canvas.fill_color(@palette[:accent]).rectangle(0, 70, PANEL_W, 6).fill
    canvas.stroke_color(@palette[:motif]).line_width(2)
    canvas.move_to(100, 76).curve_to(110, 300, p1: [ 85, 160 ], p2: [ 120, 220 ]).stroke
    [ [ 96, 140, 40 ], [ 108, 190, -40 ], [ 104, 240, 35 ], [ 114, 280, -30 ] ].each do |x, y, a|
      feuille(canvas, x + (a.positive? ? -14 : 14), y, 20, 8, a, @palette[:motif])
    end
    fleur(canvas, 110, 312)
    fleur(canvas, 45, 120)
    fleur(canvas, 165, 150)
  end

  def feuille(canvas, x, y, rx, ry, angle, couleur)
    canvas.save_graphics_state do
      canvas.translate(x, y).rotate(angle)
      canvas.fill_color(couleur).ellipse(0, 0, a: rx, b: ry).fill
    end
  end

  def fleur(canvas, x, y)
    5.times do |i|
      a = i * 2 * Math::PI / 5
      canvas.fill_color(@palette[:motif]).circle(x + 7 * Math.cos(a), y + 7 * Math.sin(a), 5).fill
    end
    canvas.fill_color(@palette[:accent]).circle(x, y, 4).fill
  end

  def etoile(canvas, x, y, r)
    canvas.stroke_color(@palette[:motif]).line_width(1)
    canvas.line(x - r, y, x + r, y).stroke
    canvas.line(x, y - r, x, y + r).stroke
  end

  def caps(text) = clean(text.to_s.upcase)
  def t(key, **args) = clean(I18n.t("gift_vouchers.pdf.#{key}", **args))
  def clean(text) = FiscalYearAccountsPdf.allocate.send(:clean, text)
end
