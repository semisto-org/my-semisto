# La lentille Finances (Phase 16) — ce qui se répète d'un écran à l'autre :
# les montants arrondis, les mois, les parts, et les deux graphiques dessinés
# côté serveur. Aucune bibliothèque de graphiques : un SVG rendu ici se lit
# sans JavaScript, se partage en visio tel quel, et reste le frère des barres
# en `div` du reste de l'application (`reports/throughput`).
module FinancioHelper
  ACCENT = "#5b5781".freeze # Prune — la couleur du QG : les finances sont à tous.

  VERDICT_TONES = {
    ok: "border-feuille-200 bg-feuille-50 text-feuille-700",
    watch: "border-humus-200 bg-humus-50 text-humus-700",
    tight: "border-danger-100 bg-danger-50 text-danger-700",
    unknown: "border-loam-200 bg-loam-50 text-loam-700"
  }.freeze

  VERDICT_DOTS = { ok: "bg-feuille-500", watch: "bg-humus-500", tight: "bg-danger-500", unknown: "bg-loam-300" }.freeze

  # « 37 287 € » — sans centimes : à l'échelle d'un écran de pilotage, les
  # centimes sont du bruit. Le détail au centime vit dans Administratif.
  def eur(cents, signed: false)
    return "–" if cents.nil?
    value = number_with_delimiter((cents.abs / 100.0).round, delimiter: "\u202F")
    sign = ""
    sign = "−" if cents.negative?
    sign = "+" if signed && cents.positive?
    "#{sign}#{value}\u00A0€"
  end

  def financio_month(date, format: :short)
    return "" unless date
    fmt = format == :long ? "%B %Y" : "%b"
    l(date, format: fmt).delete(".")
  end

  def financio_hours(hours)
    "#{number_with_delimiter(hours.to_f.round, delimiter: "\u202F")}\u00A0h"
  end

  def financio_decimal(value, digits: 1)
    return "–" if value.nil?
    number_with_precision(value, precision: digits, separator: ",", delimiter: "\u202F")
  end

  def financio_percent(ratio)
    return "–" if ratio.nil?
    "#{(ratio * 100).round} %"
  end

  # Le lien d'un écran de la lentille, structure reportée.
  def financio_link_params(extra = {}) = { structure_id: structure_param }.merge(extra)

  # ISC-1518 — la courbe de trésorerie : 12 mois réels, 3 projetés, le seuil.
  # Renvoie un hash de géométrie prêt pour la vue (les chemins SVG, les
  # positions des étiquettes) : la vue dessine, elle ne calcule pas.
  def financio_treasury_chart(points, threshold_cents:, width: 1000, height: 220)
    values = points.map(&:balance_cents) + [ threshold_cents.to_i, 0 ]
    top = values.max.to_f
    bottom = [ values.min.to_f, 0 ].min
    span = [ top - bottom, 1 ].max * 1.12
    step = width.to_f / [ points.size - 1, 1 ].max
    x = ->(i) { (i * step).round(1) }
    y = ->(v) { (height - ((v - bottom) / span * height)).round(1) }
    real = points.each_with_index.reject { |p, _| p.projected }
    projected_from = real.last&.last
    line = real.map { |p, i| "#{x.(i)},#{y.(p.balance_cents)}" }
    projection = points.each_with_index.select { |p, i| p.projected || i == projected_from }.map { |p, i| "#{x.(i)},#{y.(p.balance_cents)}" }
    {
      width: width, height: height,
      line: line.any? ? "M#{line.join(' L')}" : nil,
      area: line.any? ? "M#{line.join(' L')} L#{x.(projected_from)},#{height} L0,#{height} Z" : nil,
      projection: projection.size > 1 ? "M#{projection.join(' L')}" : nil,
      projection_x: projected_from ? ((x.(projected_from) + x.(projected_from + 1)) / 2.0).round(1) : width,
      threshold_y: threshold_cents ? y.(threshold_cents) : nil,
      zero_y: y.(0),
      labels: points.each_with_index.map { |p, i| { x: x.(i), label: financio_month(p.month), projected: p.projected } },
      now: projected_from && { x: x.(projected_from), y: y.(points[projected_from].balance_cents) }
    }
  end

  # Hauteur en pixels d'une barre, proportionnelle au maximum de la série.
  def financio_bar_height(cents, max, pixels)
    return 0 unless max.to_i.positive? && cents.to_i.positive?
    [ (cents.to_f / max * pixels).round, 2 ].max
  end

  # La couleur d'un pôle — la charte (`DashboardHelper::POLE_HEX`, par clé
  # canonique), Prune pour un pôle que la charte ne connaît pas.
  def financio_pole_hex(pole)
    DashboardHelper::POLE_HEX[pole&.canonical_key] || ACCENT
  end

  def financio_category_label(category)
    category == Financio::Ledger::UNCLASSIFIED ? t("financio.common.unclassified") : category
  end
end
