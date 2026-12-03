require "hexapdf"

# Gouvernance (priorité 4) — le registre des membres en PDF, à tenir au siège
# de l'association et à montrer à tout membre qui le demande. Même facture que
# les comptes annuels (`FiscalYearAccountsPdf`) : Lato, A4, sobre.
class MembersRegisterPdf
  INK = FiscalYearAccountsPdf::INK
  MUTED = FiscalYearAccountsPdf::MUTED
  RULE = FiscalYearAccountsPdf::RULE

  def initialize(structure, on: Date.current)
    @structure = structure
    @register = MembersRegister.new(structure)
    @on = on
  end

  def filename = "registre-des-membres-#{@structure.name.parameterize}-#{@on.iso8601}.pdf"

  def render
    composer = HexaPDF::Composer.new(page_size: :A4, margin: [ 50, 40, 60, 40 ])
    dir = FiscalYearAccountsPdf::FONT_DIR
    composer.document.config["font.map"] = { "Lato" => { none: dir.join("lato-normal.ttf").to_s, bold: dir.join("lato-bold.ttf").to_s } }
    composer.style(:base, font: "Lato", font_size: 9, line_spacing: 1.2, fill_color: INK)
    composer.style(:title, font: [ "Lato", { variant: :bold } ], font_size: 15, margin: [ 0, 0, 2 ])
    composer.style(:h1, font: [ "Lato", { variant: :bold } ], font_size: 18, margin: [ 14, 0, 2 ])
    composer.style(:muted, fill_color: MUTED, font_size: 8.5, margin: [ 0, 0, 2 ])
    composer.style(:cell, font_size: 8.5)
    composer.style(:cell_head, fill_color: MUTED, font_size: 8)

    composer.text(clean(@structure.name), style: :title)
    identity = [ t("asbl"), (t("bce", number: @structure.enterprise_number) if @structure.enterprise_number.present?),
                 clean(@structure.postal_lines.join(", ")).presence ].compact.join(" · ")
    composer.text(identity, style: :muted)
    composer.text(t("heading"), style: :h1)
    composer.text(t("as_of", date: I18n.l(@on, format: :long)), style: :muted)
    composer.text(t("legal_basis"), style: :muted)

    head = %w[number name address admitted_on left_on].map { |key| cell(composer, t("columns.#{key}"), :cell_head) }
    rows = @register.rows.map do |row|
      left = row.left_on ? "#{I18n.l(row.left_on)} (#{t("reasons.#{row.leave_reason}")})" : ""
      [ row.number.to_s, row.name, row.address.presence || t("missing_address"), (row.admitted_on ? I18n.l(row.admitted_on) : ""), left ]
        .map { |text| cell(composer, text) }
    end
    rows = [ [ cell(composer, t("empty")), cell(composer, ""), cell(composer, ""), cell(composer, ""), cell(composer, "") ] ] if rows.empty?
    composer.table([ head ] + rows, column_widths: [ 28, 130, 195, 70, 92 ], margin: [ 10, 0, 6 ],
                   cell_style: { border: { width: [ 0, 0, 0.5, 0 ], color: RULE }, padding: [ 4, 3 ] })

    footer(composer.document)
    io = StringIO.new
    composer.document.write(io, validate: false)
    io.string
  end

  private

  def t(key, **args) = clean(I18n.t("administratio.governance.register_pdf.#{key}", **args))
  def clean(text) = text.to_s.gsub(/[^\u0000-ɏ -⁯€−]/, "")
  def cell(composer, text, style = :cell) = composer.document.layout.text(clean(text), style: composer.style(style))

  def footer(doc)
    text = "#{@structure.name} · #{t("heading")} · #{I18n.l(@on)}"
    doc.pages.each_with_index do |page, index|
      page.canvas(type: :overlay).font("Lato", size: 7.5).fill_color(MUTED)
        .text(clean("#{text} · #{index + 1}/#{doc.pages.count}"), at: [ 40, 30 ])
    end
  end
end
