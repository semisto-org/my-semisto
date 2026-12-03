require "hexapdf"

# 2026-10-27 — le PDF d'une facture de vente, produit dans My Semisto (Billit le
# faisait jusqu'ici).
#
# 2026-10-28 (Michael : « notre logo carré fond prune, et donnons-lui une âme »)
# — mise en page d'après le brief d'une designeuse print : une page de carnet
# botanique. La prune du logo ouvre la page ; EB Garamond donne la voix (titre,
# objet, total, mot de fin) et Lato fait l'administratif ; papier blanc et filets
# fins ; la bande des six pôles signe le bas, comme les six feuilles de l'icône.
# Rien en aplat (encre, impression N&B) ; les totaux et le talon ne se coupent pas.
#
# Il imprime ce que la facture sait ; il ne décide de rien. Les mentions légales
# belges y sont : identité et numéro d'entreprise de l'émetteur, numéro et date,
# identité du client (et son numéro de TVA s'il en a un), détail des lignes,
# base et TVA par taux, échéance et compte à créditer.
class SalesInvoicePdf
  INK = "1d1a16"
  MUTED = "6e6355"
  RULE = "d9d2c7"
  PRUNE = "5b5781" # le fond du logo
  STUB = "f7f5f2"
  POLES = %w[6d7a00 b01a19 ef9b0d 234766 5b5781 2f6334].freeze # l'ordre des feuilles de l'icône
  LOGO = Rails.root.join("public/semisto-logo-email.png")
  WIDTH = 499 # 595 − 2 × 48

  def initialize(invoice)
    @invoice = invoice
    @structure = invoice.structure
  end

  def render
    composer = HexaPDF::Composer.new(page_size: :A4, margin: [ 40, 48, 72, 48 ])
    dir = FiscalYearAccountsPdf::FONT_DIR
    composer.document.config["font.map"] = {
      "Lato" => { none: dir.join("lato-normal.ttf").to_s, bold: dir.join("lato-bold.ttf").to_s },
      "Garamond" => { none: dir.join("eb-garamond-500.ttf").to_s }
    }
    define_styles(composer)

    header(composer)
    meta(composer)
    parties(composer)
    lines_table(composer)
    totals(composer)
    payment(composer)
    closing(composer)

    footer(composer.document)
    io = StringIO.new
    composer.document.write(io, validate: false)
    io.string
  end

  private

  def define_styles(composer)
    bold = [ "Lato", { variant: :bold } ]
    composer.style(:base, font: "Lato", font_size: 9.5, line_spacing: 1.3, fill_color: INK)
    composer.style(:issuer, font: bold, font_size: 10, margin: [ 0, 0, 2 ])
    composer.style(:issuer_line, font_size: 7.5, line_spacing: 1.6, fill_color: MUTED)
    composer.style(:doc_title, font: "Garamond", font_size: 30, fill_color: PRUNE, text_align: :right, line_spacing: 1.0)
    composer.style(:doc_number, font: bold, font_size: 11, text_align: :right, margin: [ 4, 0, 0 ])
    composer.style(:caps, font: bold, font_size: 6.5, fill_color: MUTED, character_spacing: 0.8, padding: [ 0, 0, 3 ])
    composer.style(:caps_right, font: bold, font_size: 6.5, fill_color: MUTED, character_spacing: 0.8, text_align: :right)
    composer.style(:value, font: bold, font_size: 10)
    composer.style(:buyer_name, font: bold, font_size: 10.5, margin: [ 0, 0, 3 ])
    composer.style(:buyer_line, font_size: 9.5, line_spacing: 1.55)
    composer.style(:object, font: "Garamond", font_size: 12.5, line_spacing: 1.25)
    composer.style(:muted, fill_color: MUTED, font_size: 8)
    composer.style(:cell, font_size: 9.5)
    composer.style(:cell_right, font_size: 9.5, text_align: :right)
    composer.style(:section, font: "Garamond", font_size: 12, fill_color: PRUNE, line_spacing: 1.2)
    composer.style(:sum_label, font_size: 9, fill_color: MUTED)
    composer.style(:sum_value, font_size: 9, text_align: :right)
    composer.style(:total_label, font: bold, font_size: 9, character_spacing: 0.8, padding: [ 7, 0, 0 ])
    composer.style(:total, font: "Garamond", font_size: 20, fill_color: PRUNE, text_align: :right)
    composer.style(:payment_line, font_size: 9.5)
    composer.style(:payment_value, font: bold, font_size: 11, character_spacing: 0.5)
    composer.style(:closing, font: "Garamond", font_size: 11, fill_color: PRUNE)
  end

  # Le logo (structure par défaut : Semisto), l'émetteur, puis le titre à droite.
  def header(composer)
    identity = @structure.postal_lines.dup
    identity << t("enterprise_number", number: @structure.enterprise_number) if @structure.enterprise_number.present?
    identity << t("vat_number", number: "BE#{@structure.vat_digits}") if @structure.vat_digits.present? && !@structure.franchise?
    identity << @structure.email.presence
    identity << @structure.website.to_s.sub(%r{\Ahttps?://(www\.)?}, "").presence
    # Une seule boîte de texte pour toutes les lignes : c'est là que l'interligne
    # du style s'applique (une boîte par ligne les collait l'une à l'autre).
    issuer = [ cell(composer, @structure.name, :issuer), cell(composer, identity.compact_blank.join("\n"), :issuer_line) ]
    title = [ cell(composer, t(@invoice.credit_note? ? "title_credit_note" : "title_invoice"), :doc_title),
              cell(composer, @invoice.reference ? t("number_value", number: @invoice.reference) : t("draft"), :doc_number) ]

    row = [ stack(composer, issuer), stack(composer, title) ]
    widths = [ 230, 269 ]
    if logo?
      row.unshift(composer.document.layout.image(LOGO.to_s, width: 72, height: 72))
      widths = [ 86, 200, 213 ]
    end
    composer.table([ row ], column_widths: widths, cell_style: { border: { width: 0 }, padding: 0 })
  end

  # Le bandeau : date, échéance, référence, montant dû. Filet prune au-dessus.
  def meta(composer)
    items = [ [ t("issue_date"), date(@invoice.issue_date) ] ]
    items << [ t("due_date"), date(@invoice.due_date) ] unless @invoice.credit_note?
    items << [ t("buyer_reference"), @invoice.buyer_reference ] if @invoice.buyer_reference.present?
    items << [ t("credited_invoice"), t("number_value", number: @invoice.credited_invoice.reference) ] if @invoice.credited_invoice&.reference
    items << [ t(@invoice.credit_note? ? "amount_credited" : "amount_due"), money(@invoice.total_incl_vat_cents) ]
    row = items.map { |label, value| stack(composer, [ cell(composer, caps(label), :caps), cell(composer, value, :value) ]) }
    composer.table([ row ], column_widths: [ WIDTH.to_f / row.size ] * row.size, margin: [ 14, 0, 0 ],
                   cell_style: { border: { width: [ 0.75, 0, 0.4, 0 ], color: [ PRUNE, PRUNE, RULE, PRUNE ] }, padding: [ 12, 0, 10, 0 ] })
  end

  def parties(composer)
    b = @invoice.buyer
    buyer_lines = [ b[:street], [ b[:postal_code], b[:city] ].compact_blank.join(" "),
                    (country_name(b[:country]) unless b[:country].to_s.upcase == "BE"),
                    (t("vat_number", number: b[:vat_number]) if b[:vat_number].present?) ].compact_blank
    left = [ cell(composer, caps(t("billed_to")), :caps), cell(composer, b[:name], :buyer_name) ]
    left << cell(composer, buyer_lines.join("\n"), :buyer_line) if buyer_lines.any?
    object = [ cell(composer, caps(t("object")), :caps), cell(composer, @invoice.title, :object) ]
    composer.table([ [ stack(composer, left), stack(composer, object) ] ], column_widths: [ 259, 240 ],
                   margin: [ 22, 0, 0 ], cell_style: { border: { width: 0 }, padding: [ 0, 19, 0, 0 ] })
  end

  # 2026-10-28 — une facture saisie TVAC montre ses prix et ses lignes TVAC (ce
  # que le client a vu affiché) ; HT et TVA par taux restent dans les totaux.
  # L'en-tête se répète sur chaque page.
  #
  # 2026-11-03 : un séparateur (`section`) s'imprime en titre de section sur
  # toute la largeur, en Garamond prune, avec un peu d'air au-dessus.
  def lines_table(composer)
    incl = @invoice.prices_include_vat?
    heads = [ [ "columns.description", :caps ], [ "columns.quantity", :caps_right ],
              [ incl ? "columns.unit_price_incl" : "columns.unit_price", :caps_right ], [ "columns.vat", :caps_right ],
              [ incl ? "columns.amount_incl" : "columns.amount", :caps_right ] ]
    header = lambda do |_table|
      [ heads.map { |key, style| { content: cell(composer, caps(t(key)), style), border: { width: [ 0, 0, 0.75, 0 ], color: INK } } } ]
    end
    lines = @invoice.ordered_lines
    rows = lines.each_with_index.map do |line, index|
      closing = index == lines.size - 1
      if line.section?
        border = { width: [ 0, 0, closing ? 0.75 : 0.4, 0 ], color: closing ? INK : RULE }
        next [ { content: cell(composer, line.description, :section), col_span: 5, padding: [ index.zero? ? 9 : 16, 4, 5 ], border: border } ]
      end
      cells = [ cell(composer, line.description), cell(composer, quantity(line.quantity), :cell_right),
                cell(composer, money(line.sign * line.unit_price_cents), :cell_right), cell(composer, rate(line.vat_rate), :cell_right),
                cell(composer, money(incl ? line.gross_cents : line.amount_excl_vat_cents), :cell_right) ]
      closing ? cells.map { |box| { content: box, border: { width: [ 0, 0, 0.75, 0 ], color: INK } } } : cells
    end
    composer.table(rows, column_widths: [ 241, 50, 78, 50, 80 ], header: header, margin: [ 24, 0, 0 ],
                   cell_style: { border: { width: [ 0, 0, 0.4, 0 ], color: RULE }, padding: [ 7, 4 ] })
  end

  # Les totaux, d'un bloc : HTVA, TVA par taux, puis le total TVAC entre deux
  # filets prune, en Garamond.
  def totals(composer)
    layout = composer.document.layout
    rows = [ [ t("total_excl_vat"), money(@invoice.amount_excl_vat_cents) ] ]
    @invoice.vat_breakdown.each do |g|
      rows << [ t("vat_line", rate: rate(g[:rate]), base: money(g[:base_cents])), money(g[:vat_cents]) ]
    end
    cells = rows.map { |label, value| [ cell(composer, ""), cell(composer, label, :sum_label), cell(composer, value, :sum_value) ] }
    cells << [ { content: cell(composer, ""), col_span: 3, min_height: 6, padding: 0 } ]
    framed = { border: { width: [ 0.75, 0, 0.75, 0 ], color: PRUNE }, padding: [ 8, 4 ] }
    cells << [ cell(composer, ""), framed.merge(content: cell(composer, caps(t("total_incl_vat")), :total_label)),
               framed.merge(content: cell(composer, money(@invoice.total_incl_vat_cents), :total)) ]
    table = layout.table(cells, column_widths: [ 249, 120, 130 ], cell_style: { border: { width: 0 }, padding: [ 3, 4 ] })
    composer.draw_box(layout.container(style: { margin: [ 10, 0, 0 ] }) { |c| c << table })
  end

  # Le talon de paiement : un encadré clair, l'IBAN et la communication en
  # grand ; la note et les conditions dessous.
  def payment(composer)
    if @structure.franchise?
      composer.text(t("franchise"), style: :muted, margin: [ 20, 0, 0 ])
    elsif @invoice.vat_breakdown.any? { _1[:rate] == "intracom" }
      composer.text(t("intracom"), style: :muted, margin: [ 20, 0, 0 ])
    end

    layout = composer.document.layout
    pay = @invoice.credit_note? ? credit_stub(composer) : payment_stub(composer)
    stub = layout.container(style: { background_color: STUB, border: { width: 0.5, color: RULE }, padding: [ 12, 14 ],
                                     margin: [ 26, 0, 0 ] }) { |c| pay.each { c << _1 } }
    composer.draw_box(stub)

    composer.text(clean(@invoice.note), style: :muted, margin: [ 10, 0, 0 ]) if @invoice.note.present?
    composer.text(clean(t("terms", url: @structure.terms_url)), style: :muted, margin: [ 10, 0, 0 ]) if @structure.terms_url.present?
  end

  def payment_stub(composer)
    pay = []
    pay << cell(composer, caps(t("payment_heading")), :caps)
    pay << cell(composer, t("payment", amount: money(@invoice.total_incl_vat_cents), date: date(@invoice.due_date),
                            iban: @structure.iban, name: @structure.name), :payment_line)
    values = [ [ t("iban"), @structure.iban ] ]
    values << [ t("communication_label"), @invoice.structured_communication ] if @invoice.structured_communication
    columns = values.map { |label, value| stack(composer, [ cell(composer, caps(label), :caps), cell(composer, value, :payment_value) ]) }
    pay << composer.document.layout.table([ columns ], column_widths: [ 200, 268 ].first(columns.size), style: { margin: [ 10, 0, 0 ] },
                                          cell_style: { border: { width: 0 }, padding: 0 })
  end

  # Une note de crédit ne demande rien : elle dit quelle facture elle annule.
  def credit_stub(composer)
    credited = @invoice.credited_invoice
    text = if credited&.reference
      t("credit_text", number: credited.reference, date: date(credited.issue_date), amount: money(@invoice.total_incl_vat_cents))
    else
      t("credit_text_draft", amount: money(@invoice.total_incl_vat_cents))
    end
    [ cell(composer, caps(t("credit_heading")), :caps), cell(composer, text, :payment_line) ]
  end

  # Le mot de fin : un filet prune court, puis une phrase de mission.
  def closing(composer)
    return if @invoice.credit_note?
    rule = composer.document.layout.box(width: 24, height: 0.75, style: { background_color: PRUNE, margin: [ 22, 0, 8 ] })
    composer.draw_box(rule)
    composer.text(t("closing"), style: :closing)
  end

  # Chaque page : la bande des six pôles, puis l'identité et la pagination.
  def footer(doc)
    left = [ @structure.name, ("BE #{@structure.enterprise_number}" if @structure.enterprise_number.present?),
             (@structure.iban if @structure.iban.present?) ].compact.join(" · ")
    doc.pages.each_with_index do |page, index|
      canvas = page.canvas(type: :overlay)
      POLES.each_with_index { |hex, i| canvas.fill_color(hex).rectangle(48 + i * 12, 842 - 808, 12, 2).fill }
      canvas.font("Lato", size: 7).fill_color(MUTED)
      canvas.text(clean(left), at: [ 48, 842 - 824 ])
      right = clean("#{@invoice.label} · #{t("page", number: index + 1, count: doc.pages.count)}")
      width = canvas.font.decode_utf8(right).sum(&:width) * 7 / 1000.0
      canvas.text(right, at: [ 547 - width, 842 - 824 ])
    end
  end

  def logo? = @structure.default? && File.exist?(LOGO)

  def stack(composer, boxes)
    composer.document.layout.container { |c| boxes.each { |box| c << box } }
  end

  def caps(text) = text.to_s.upcase
  def t(key, **args) = clean(I18n.t("administratio.sales_invoices.pdf.#{key}", **args))
  def clean(text) = FiscalYearAccountsPdf.allocate.send(:clean, text)
  def cell(composer, text, style = :cell) = composer.document.layout.text(clean(text), style: composer.style(style))
  def date(value) = value ? I18n.l(value) : ""
  def money(cents) = ActiveSupport::NumberHelper.number_to_currency(cents.to_i / 100.0, unit: "€", format: "%n %u", separator: ",", delimiter: " ", precision: 2)
  def quantity(q) = ActiveSupport::NumberHelper.number_to_rounded(q, precision: 3, strip_insignificant_zeros: true, separator: ",")
  def rate(value) = value.to_s.match?(/\A\d/) ? "#{value.to_s.tr(".", ",")} %" : I18n.t("administratio.sales_invoices.pdf.rates.#{value}", default: value.to_s)
  def country_name(code) = I18n.t("administratio.sales_invoices.countries.#{code.to_s.upcase}", default: code.to_s.upcase)
end
