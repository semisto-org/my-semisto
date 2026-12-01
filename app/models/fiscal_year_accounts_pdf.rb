require "hexapdf"

# Administratio — les COMPTES ANNUELS d'une structure, en PDF (audit comptable
# 2026-10-20, priorité 3). Le document que le conseil d'administration soumet
# à l'assemblée générale, puis dépose au greffe du tribunal de l'entreprise :
# l'état des recettes et dépenses au modèle d'une petite ASBL en comptabilité
# simplifiée (AR du 29 avril 2019), avec l'exercice précédent en regard, puis
# l'annexe — règles d'évaluation, état du patrimoine, droits et engagements.
#
# Tout vient de `FiscalYear#legal` : figé si l'exercice est clôturé. Ouvert,
# chaque page porte « Projet » : on ne dépose pas des comptes qui bougent encore.
class FiscalYearAccountsPdf
  A4 = :A4
  # Lato, la police de My Semisto, en TrueType (convertie des woff2 du site,
  # licence OFL) : les polices standard du PDF ignorent « · », « − »…
  FONT_DIR = Rails.root.join("lib/fonts")
  INK = "1d1a16"
  MUTED = "6e6355"
  RULE = "d9d2c7"

  def initialize(fiscal_year)
    @year = fiscal_year
    @structure = fiscal_year.structure
    @legal = fiscal_year.legal
    previous = fiscal_year.previous
    @previous_legal = previous&.legal
    @previous_label = previous&.label
  end

  def filename = "comptes-annuels-#{@structure.name.parameterize}-#{@year.label.parameterize}.pdf"

  def render
    composer = HexaPDF::Composer.new(page_size: A4, margin: [ 56, 50, 64, 50 ])
    composer.document.config["font.map"] = {
      "Lato" => { none: FONT_DIR.join("lato-normal.ttf").to_s, bold: FONT_DIR.join("lato-bold.ttf").to_s }
    }
    define_styles(composer)

    composer.text(clean(@structure.name), style: :title)
    identity = [ t("pdf.asbl"), (t("pdf.bce", number: @structure.enterprise_number) if @structure.enterprise_number.present?),
                 clean(@structure.postal_lines.join(", ")).presence ].compact.join(" · ")
    composer.text(identity, style: :muted)
    composer.text(t("pdf.heading", label: @year.label), style: :h1)
    composer.text(t("pdf.period", from: I18n.l(@year.starts_on, format: :long), to: I18n.l(@year.ends_on, format: :long)), style: :muted)
    composer.text(@year.closed? ? t("pdf.closed", date: I18n.l(@year.closed_at.to_date, format: :long)) : t("pdf.draft"),
                  style: @year.closed? ? :muted : :warning)

    composer.text(t("pdf.statement"), style: :h2)
    composer.text(t("pdf.basis.#{@year.closed? ? @year.closing["basis"] : @year.report.basis}"), style: :muted)
    statement_table(composer, :expenses, Expense::LEGAL_RUBRICS)
    statement_table(composer, :revenues, Revenue::LEGAL_RUBRICS)
    result_table(composer)

    composer.text(t("pdf.annex"), style: :h2)
    composer.text(t("pdf.rules"), style: :h3)
    paragraphs(composer, @legal["regles_evaluation"])
    composer.text(t("pdf.patrimoine", date: I18n.l(@year.ends_on, format: :long)), style: :h3)
    patrimoine_table(composer, "avoirs", FiscalYearReport::AVOIRS)
    patrimoine_table(composer, "dettes", FiscalYearReport::DETTES)
    composer.text(t("pdf.engagements"), style: :h3)
    paragraphs(composer, @legal["droits_engagements"].presence || t("pdf.none"))
    if @legal["informations"].present?
      composer.text(t("pdf.informations"), style: :h3)
      paragraphs(composer, @legal["informations"])
    end

    composer.text(t("pdf.approval"), style: :h3)
    composer.text(t("pdf.approval_line"), style: :body)

    draw_footers(composer.document)
    io = StringIO.new
    composer.document.write(io, validate: false)
    io.string
  end

  private

  def t(key, **args) = clean(I18n.t("administratio.fiscal_years.#{key}", **args))

  # Lato couvre le latin et la ponctuation, pas les émojis ni les autres
  # écritures : ce qu'elle ne sait pas dessiner est retiré plutôt que d'échouer.
  def clean(text)
    text.to_s.gsub(/[^\u0000-\u024F\u2000-\u206F\u20AC\u2212]/, "")
  end

  def define_styles(composer)
    composer.style(:base, font: "Lato", font_size: 9.5, line_spacing: 1.25, fill_color: INK)
    composer.style(:title, font: [ "Lato", { variant: :bold } ], font_size: 15, margin: [ 0, 0, 2 ])
    composer.style(:h1, font: [ "Lato", { variant: :bold } ], font_size: 19, margin: [ 18, 0, 2 ])
    composer.style(:h2, font: [ "Lato", { variant: :bold } ], font_size: 12.5, margin: [ 20, 0, 4 ])
    composer.style(:h3, font: [ "Lato", { variant: :bold } ], font_size: 10.5, margin: [ 14, 0, 4 ])
    composer.style(:body, margin: [ 0, 0, 4 ])
    composer.style(:muted, fill_color: MUTED, font_size: 9, margin: [ 0, 0, 2 ])
    composer.style(:warning, fill_color: "9d301f", font: [ "Lato", { variant: :bold } ], font_size: 9, margin: [ 2, 0, 2 ])
    composer.style(:cell, font_size: 9.5)
    composer.style(:cell_right, font_size: 9.5, text_align: :right)
    composer.style(:cell_strong, font: [ "Lato", { variant: :bold } ], font_size: 9.5)
    composer.style(:cell_strong_right, font: [ "Lato", { variant: :bold } ], font_size: 9.5, text_align: :right)
    composer.style(:cell_head, fill_color: MUTED, font_size: 8.5)
    composer.style(:cell_head_right, fill_color: MUTED, font_size: 8.5, text_align: :right)
  end

  # Pied de chaque page : la structure, l'exercice, le sceau du journal s'il
  # est clos, la pagination. Posé une fois le flux composé (le total est connu).
  def draw_footers(doc)
    seal = @year.closing.to_h["journal_seal"]
    text = [ @structure.name, t("pdf.heading", label: @year.label),
             (t("pdf.seal", sequence: seal["sequence"], hash: seal["entry_hash"].to_s.first(12)) if seal),
             (t("pdf.draft_short") unless @year.closed?) ].compact.join(" · ")
    doc.pages.each_with_index do |page, index|
      canvas = page.canvas(type: :overlay)
      canvas.font("Lato", size: 7.5).fill_color(MUTED)
      canvas.text(clean("#{text} · #{index + 1}/#{doc.pages.count}"), at: [ 50, 32 ])
    end
  end

  def cell(composer, text, style = :cell) = composer.document.layout.text(clean(text), style: composer.style(style))

  def head_row(composer, label)
    row = [ cell(composer, label, :cell_head), cell(composer, t("pdf.this_year", label: @year.label), :cell_head_right) ]
    row << cell(composer, t("pdf.this_year", label: @previous_label), :cell_head_right) if @previous_legal
    row
  end

  def widths = @previous_legal ? [ 295, 100, 100 ] : [ 395, 100 ]

  def statement_table(composer, kind, rubrics)
    current = @legal[kind.to_s]
    previous = @previous_legal&.dig(kind.to_s)
    rows = rubrics.map do |rubric|
      row = [ cell(composer, t("pdf.rubrics.#{rubric}")), cell(composer, money(current[rubric]), :cell_right) ]
      row << cell(composer, money(previous[rubric]), :cell_right) if previous
      row
    end
    total = [ cell(composer, t("pdf.total_#{kind}"), :cell_strong), cell(composer, money(current.values.sum), :cell_strong_right) ]
    total << cell(composer, money(previous.values.sum), :cell_strong_right) if previous
    table(composer, [ head_row(composer, t("pdf.#{kind}")) ] + rows + [ total ])
  end

  def result_table(composer)
    current = @legal["revenues"].values.sum - @legal["expenses"].values.sum
    row = [ cell(composer, t("pdf.result"), :cell_strong), cell(composer, money(current), :cell_strong_right) ]
    if @previous_legal
      previous = @previous_legal["revenues"].values.sum - @previous_legal["expenses"].values.sum
      row << cell(composer, money(previous), :cell_strong_right)
    end
    table(composer, [ row ])
  end

  def patrimoine_table(composer, side, keys)
    values = @legal.dig("patrimoine", side) || {}
    rows = keys.map { |key| [ cell(composer, t("pdf.patrimoine_items.#{key}")), cell(composer, money(values[key]), :cell_right) ] }
    total = [ cell(composer, t("pdf.total_#{side}"), :cell_strong), cell(composer, money(values.values.sum), :cell_strong_right) ]
    head = [ cell(composer, t("pdf.#{side}"), :cell_head), cell(composer, I18n.l(@year.ends_on), :cell_head_right) ]
    table(composer, [ head ] + rows + [ total ], [ 395, 100 ])
  end

  def table(composer, rows, column_widths = widths)
    composer.table(rows, column_widths: column_widths, margin: [ 4, 0, 6 ],
                   cell_style: { border: { width: [ 0, 0, 0.5, 0 ], color: RULE }, padding: [ 4, 2 ] })
  end

  def paragraphs(composer, text)
    clean(text).split(/\n{2,}/).each { |para| composer.text(para.strip, style: :body) }
  end

  # « 12 345,67 € », sans espace fine (absente des polices standard du PDF).
  def money(cents)
    value = cents.to_i / 100.0
    whole, decimals = format("%.2f", value.abs).split(".")
    whole = whole.reverse.scan(/\d{1,3}/).join(".").reverse
    "#{"-" if value.negative?}#{whole},#{decimals} €"
  end
end
