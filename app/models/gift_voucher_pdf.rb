require "hexapdf"

# 2026-12-09, LE BON-CADEAU ACADEMY À IMPRIMER OU À TRANSFÉRER.
# 2026-12-10 : visuel retravaillé à la demande de Michael.
#
# Une carte A5 paysage sur papier crème. À gauche, l'illustration choisie,
# dessinée à l'encre (Magnific, 2026-12-13) : un arbre fruitier et sa guirlande
# (fête), un pommier chargé et son panier (anniversaire), un arbre en fleurs
# (printemps). À droite, ce que le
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
  PAPER = "f7f3ec" # le papier des illustrations
  RULE = "dcd3c4"
  ILLUSTRATIONS = Rails.root.join("app/assets/images/gift_vouchers")
  INK = "1d1a16"
  MUTED = "6e6355"
  TEXT_X = PANEL_W + 36
  TEXT_W = PAGE_W - TEXT_X - 36
  TICKET_H = 92.0
  TICKET_Y = 34.0

  # Les couleurs du texte, accordées à l'illustration : encre du code, accent.
  PALETTES = {
    "fete" => { background: "5b5781", accent: "e0a83a" },
    "anniversaire" => { background: "b01a19", accent: "e0a83a" },
    "printemps" => { background: "2f6334", accent: "e0a83a" }
  }.freeze

  def initialize(voucher)
    @voucher = voucher
    @palette = PALETTES.fetch(voucher.illustration, PALETTES["fete"])
  end

  # 2026-12-15 : tous les bons d'une commande entreprise dans UN PDF, une page
  # par bon (l'illustration, la même pour tous, n'est embarquée qu'une fois).
  def self.render_many(vouchers) = new(vouchers.first).render(vouchers)

  def self.order_filename(order)
    "bons-cadeaux-#{order.company_name.parameterize.presence || order.id}.pdf"
  end

  def render(vouchers = [ @voucher ])
    @doc = HexaPDF::Document.new
    dir = FiscalYearAccountsPdf::FONT_DIR
    @doc.config["font.map"] = {
      "Lato" => { none: dir.join("lato-normal.ttf").to_s, bold: dir.join("lato-bold.ttf").to_s },
      "Garamond" => { none: dir.join("eb-garamond-500.ttf").to_s }
    }
    @logos = {}
    vouchers.each do |voucher|
      @voucher = voucher
      @palette = PALETTES.fetch(voucher.illustration, PALETTES["fete"])
      @page = @doc.pages.add([ 0, 0, PAGE_W, PAGE_H ])
      canvas = @page.canvas
      canvas.fill_color(PAPER).rectangle(0, 0, PAGE_W, PAGE_H).fill
      panel(canvas)
      logo(canvas)
      content(canvas)
    end
    io = StringIO.new
    @doc.write(io, validate: false)
    io.string
  end

  private

  # ── Le texte ──────────────────────────────────────────────────────────────

  def content(canvas)
    top = PAGE_H - 40
    top = place(canvas, caps(t("eyebrow")), top, font: [ "Lato", :bold ], size: 7.5, color: @palette[:background], spacing: 1.6)
    canvas.fill_color(@palette[:accent]).rectangle(TEXT_X, top - 8, 28, 1.6).fill
    top -= 20
    name = clean(@voucher.kind.name)
    top = place(canvas, name, top, font: "Garamond", size: name.length > 24 ? 24 : 30, line: 1.05)
    top -= 4
    top = if recipient.present?
      place(canvas, clean(t("for", name: recipient)), top, font: "Garamond", size: 17, color: INK)
    else
      blank_recipient(canvas, top)
    end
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
      canvas.stroke_color(@palette[:background]).line_width(0.9).line_dash_pattern([ 3, 2.5 ])
      canvas.rectangle(x, y, w, TICKET_H, radius: 8).stroke
    end
    # Les encoches : un demi-cercle découpé dans chaque bord, cerné comme le cadre.
    cy = y + TICKET_H / 2
    [ [ x, -90, 90 ], [ x + w, 90, 270 ] ].each do |cx, from, to|
      canvas.fill_color(PAPER).circle(cx, cy, 10).fill
      canvas.save_graphics_state do
        canvas.stroke_color(@palette[:background]).line_width(0.9).line_dash_pattern([ 3, 2.5 ])
        canvas.arc(cx, cy, a: 10, start_angle: from, end_angle: to).stroke
      end
    end

    inner = x + 22
    top = y + TICKET_H - 16
    top = place(canvas, caps(t("code_label")), top, x: inner, width: w - 44, font: [ "Lato", :bold ], size: 7, color: MUTED, spacing: 1.4)
    top -= 4
    top = place(canvas, @voucher.code, top, x: inner, width: w - 44, font: [ "Lato", :bold ], size: 21, color: @palette[:background], spacing: 2.4)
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

  # Un bon d'entreprise n'a pas de nom : « Pour » et une ligne à compléter.
  def recipient = @voucher.business? ? @voucher.recipient_name.presence : (@voucher.recipient_name.presence || @voucher.holder_name)

  def blank_recipient(canvas, top)
    label = t("for_blank")
    bottom = place(canvas, label, top, font: "Garamond", size: 17, color: INK)
    start = TEXT_X + @doc.fonts.add("Garamond").decode_utf8(label).sum { _1.width } * 17 / 1000.0 + 6
    canvas.save_graphics_state do
      canvas.stroke_color(MUTED).line_width(0.6).line_dash_pattern([ 1.2, 2 ])
      canvas.line(start, bottom + 5, [ start + 200, TEXT_X + TEXT_W ].min, bottom + 5).stroke
    end
    bottom
  end

  # Le logo de l'entreprise (commande entreprise, 2026-12-15) : en haut à
  # droite, dans une boîte de 110 × 36 pt, proportions gardées.
  LOGO_BOX = [ 110.0, 36.0 ].freeze

  def logo(canvas)
    order = @voucher.order
    return unless order&.logo&.attached?

    image = @logos[order.id] ||= begin
      @doc.images.add(StringIO.new(order.logo.download))
    rescue StandardError
      false
    end
    return unless image

    box_w, box_h = LOGO_BOX
    scale = [ box_w / image.width, box_h / image.height ].min
    w = image.width * scale
    h = image.height * scale
    canvas.image(image, at: [ PAGE_W - 36 - w, PAGE_H - 26 - h ], width: w, height: h)
  end

  # ── Le panneau illustré ───────────────────────────────────────────────────

  # L'illustration de l'occasion (Magnific, 2026-12-13, style encre des
  # illustrations de semisto.org), à pleine hauteur, recadrée au centre.
  def panel(canvas)
    path = ILLUSTRATIONS.join("#{@voucher.illustration}.jpg")
    path = ILLUSTRATIONS.join("fete.jpg") unless path.exist?
    image = @doc.images.add(path.to_s)
    width = PAGE_H * image.width / image.height.to_f
    canvas.save_graphics_state do
      canvas.rectangle(0, 0, PANEL_W, PAGE_H).clip_path.end_path
      canvas.image(image, at: [ (PANEL_W - width) / 2, 0 ], width: width, height: PAGE_H)
    end
    canvas.stroke_color(RULE).line_width(0.6).line(PANEL_W, 28, PANEL_W, PAGE_H - 28).stroke
  end


  def caps(text) = clean(text.to_s.upcase)
  def t(key, **args) = clean(I18n.t("gift_vouchers.pdf.#{key}", **args))
  def clean(text) = FiscalYearAccountsPdf.allocate.send(:clean, text)
end
