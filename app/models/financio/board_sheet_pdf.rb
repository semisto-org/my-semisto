require "hexapdf"

# « Fiche pour le CA »: one A4 page read from the overview's own JSON, so the
# sheet handed out at the board meeting says what the screen says. No name of a
# person, only totals.
module Financio
  class BoardSheetPdf
    FONT_DIR = Rails.root.join("lib/fonts")
    WIDTH = 495 # A4 minus its two margins
    CHART_HEIGHT = 130
    INK = "1d1a16"
    MUTED = "6e6355"
    RULE = "d9d2c7"
    PLUM = "5b2c6f"
    HONEY = "e0a526"
    AHEAD = "f3edf7"
    RED = "9d301f"
    VERDICTS = { "ok" => "3f7d4e", "watch" => "b7791f", "tight" => RED, "unknown" => MUTED }.freeze

    def initialize(page)
      @page = page.as_json
      @year = page.year
    end

    def filename = "fiche-ca-#{@page.dig(:frame, :structure_name).parameterize}-#{@year}.pdf"

    def render
      composer = HexaPDF::Composer.new(page_size: :A4, margin: [ 44, 50, 44, 50 ])
      composer.document.config["font.map"] = {
        "Lato" => { none: FONT_DIR.join("lato-normal.ttf").to_s, bold: FONT_DIR.join("lato-bold.ttf").to_s }
      }
      define_styles(composer)
      composer.text(clean(I18n.t("financio.board_sheet.title")), style: :title)
      composer.text(clean("#{@page.dig(:frame, :structure_name)} · #{@page[:subtitle]}"), style: :muted)
      composer.formatted_text([ { text: clean("#{@page.dig(:verdict, :title)}. "), style: :strong, fill_color: VERDICTS.fetch(@page.dig(:verdict, :key)) },
                                { text: clean(@page.dig(:verdict, :text)) } ], margin: [ 12, 0, 4 ])
      kpis(composer)
      chart(composer)
      poles(composer)
      decide(composer)
      footer(composer.document)
      io = StringIO.new
      composer.document.write(io, validate: false)
      io.string
    end

    private

    # Lato has the Latin letters and the punctuation; a sign it cannot draw is
    # dropped, and the narrow spaces become plain ones.
    def clean(text) = text.to_s.tr("\u202F\u2009", "\u00A0").gsub(/[^\u0000-\u024F\u2010-\u2027\u20AC\u2212]/, "")

    def define_styles(composer)
      bold = [ "Lato", { variant: :bold } ]
      composer.style(:base, font: "Lato", font_size: 9.5, line_spacing: 1.25, fill_color: INK)
      composer.style(:title, font: bold, font_size: 19, margin: [ 0, 0, 2 ])
      composer.style(:h2, font: bold, font_size: 12, margin: [ 14, 0, 4 ])
      composer.style(:muted, fill_color: MUTED, font_size: 8.5)
      composer.style(:muted_right, fill_color: MUTED, font_size: 8.5, text_align: :right)
      composer.style(:late, fill_color: RED, font_size: 8.5)
      composer.style(:strong, font: bold)
      composer.style(:figure, font: bold, font_size: 17, margin: [ 2, 0, 1 ])
      composer.style(:right, text_align: :right)
      composer.style(:strong_right, font: bold, text_align: :right)
    end

    def cell(composer, text, style = :base) = composer.document.layout.text(clean(text), style: composer.style(style))

    def kpis(composer)
      row = @page[:kpis].values.map do |kpi|
        [ cell(composer, kpi[:label], :muted), cell(composer, kpi[:value], :figure), cell(composer, kpi[:sub], kpi[:late] ? :late : :muted) ]
      end
      composer.table([ row ], column_widths: Array.new(4, WIDTH / 4.0), margin: [ 8, 0, 0 ],
                     cell_style: { border: { width: [ 0.5, 0, 0.5, 0 ], color: RULE }, padding: [ 8, 8, 8, 0 ] })
    end

    def chart(composer)
      months = @page[:months]
      composer.text(clean(months[:title]), style: :h2)
      composer.box(:base, width: WIDTH, height: CHART_HEIGHT) { |canvas, _box| draw_chart(canvas, months) }
      composer.text(clean(months[:note]), style: :muted) if months[:note]
    end

    # The bars of the screen: heights are already percents of the scale.
    def draw_chart(canvas, months)
      left, base, top = 30, 16, CHART_HEIGHT - 20
      scale = (top - base) / 100.0
      step = (WIDTH - left) / months[:items].size.to_f
      ahead = months[:items].count { _1[:projected] }
      canvas.fill_color(AHEAD).rectangle(WIDTH - ahead * step, base, ahead * step, top - base).fill if ahead.positive?
      canvas.font("Lato", size: 7.5)
      months[:ticks].each do |tick|
        y = base + tick[:percent] * scale
        canvas.stroke_color(RULE).line_width(0.5).line(left, y, WIDTH, y).stroke
        canvas.fill_color(MUTED).text(clean(tick[:label]), at: [ 0, y - 2.5 ])
      end
      bar = [ step * 0.32, 11 ].min
      months[:items].each_with_index do |month, index|
        middle = left + step * (index + 0.5)
        canvas.opacity(fill_alpha: month[:projected] ? 0.45 : 1.0) do
          canvas.fill_color(PLUM).rectangle(middle - bar - 0.5, base, bar, month[:revenues] * scale).fill if month[:revenues].positive?
          canvas.fill_color(HONEY).rectangle(middle + 0.5, base, bar, month[:expenses] * scale).fill if month[:expenses].positive?
        end
        canvas.fill_color(MUTED).text(clean(month[:letter]), at: [ middle - 2.5, 5 ])
      end
      legend = [ [ PLUM, months[:revenues] ], [ HONEY, months[:expenses] ], ([ AHEAD, months[:projected] ] if months[:projected]) ].compact
      legend.each_with_index do |(color, label), index|
        x = left + index * 75
        canvas.fill_color(color).rectangle(x, CHART_HEIGHT - 10, 7, 7).fill
        canvas.fill_color(MUTED).text(clean(label), at: [ x + 11, CHART_HEIGHT - 9 ])
      end
    end

    def poles(composer)
      block = @page[:poles] or return

      keys = %w[pole revenues expenses result]
      head = keys.map.with_index { |key, i| cell(composer, block[:columns][key], i.zero? ? :muted : :muted_right) }
      rows = block[:rows].map do |row|
        [ cell(composer, row[:label], :strong), cell(composer, row[:revenues], :right), cell(composer, row[:expenses], :right), cell(composer, row[:result], :strong_right) ]
      end
      composer.text(clean(block[:title]), style: :h2)
      composer.table([ head ] + rows, column_widths: [ WIDTH - 270, 90, 90, 90 ],
                     cell_style: { border: { width: [ 0, 0, 0.5, 0 ], color: RULE }, padding: [ 3, 2 ] })
    end

    def decide(composer)
      return if @page[:decide].empty?

      composer.text(clean(I18n.t("financio.board_sheet.decide")), style: :h2)
      @page[:decide].each do |item|
        composer.formatted_text([ { text: clean(item[:title]), style: :strong }, { text: clean(" · #{item[:detail]}"), style: :muted } ], margin: [ 0, 0, 3 ])
      end
    end

    def footer(document)
      text = I18n.t("financio.board_sheet.footer", structure: @page.dig(:frame, :structure_name), date: I18n.l(Date.current, format: :long))
      document.pages.each do |page|
        canvas = page.canvas(type: :overlay)
        canvas.font("Lato", size: 7.5).fill_color(MUTED).text(clean(text), at: [ 50, 24 ])
      end
    end
  end
end
