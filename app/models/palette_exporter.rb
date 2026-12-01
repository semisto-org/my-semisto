require "csv"

# 7b.4-V1 T4b (ISC-492) — l'export tableur de la palette : les colonnes de la
# vue courante, les NOMBRES en nombres (jamais de chaînes localisées — le bug
# `NaN` du prototype est l'anti-critère), compatible Google Sheets en `.xlsx`
# comme en `.csv`. Une table de valeurs typées, deux sérialisations.
class PaletteExporter
  # `assigned` : un `PlantedQuantities` — la même addition que l'écran.
  def initialize(view:, rows:, assigned:, availability: nil)
    @view = view
    @rows = rows
    @assigned = assigned
    @availability_map = availability
  end

  def filename = "palette-#{@view}"
  def headers = columns.map { |key| I18n.t("conceptio.editor.palette.cols.#{key}") }
  def table = @rows.map { |recording| columns.map { |key| value_for(recording.recordable, key) } }

  def to_csv
    CSV.generate do |csv|
      csv << headers
      table.each { |row| csv << row }
    end
  end

  def to_xlsx
    package = Axlsx::Package.new
    package.workbook.add_worksheet(name: I18n.t("conceptio.editor.palette.title")) do |sheet|
      sheet.add_row(headers)
      table.each { |row| sheet.add_row(row) }
    end
    package.to_stream.read
  end

  private

  def columns = ConceptioHelper::PALETTE_COLUMNS.fetch(@view)

  def value_for(item, key)
    species = item.species
    case key
    # Réponse 12 — la liste de chantier porte ce que Planto sait quand personne
    # ne l'a réécrit : c'est là que la lecture du catalogue paie vraiment.
    when "pruning", "productivity" then PlantTraits.for(item, key).value
    when "name", "common_name" then item.display_name
    when "latin" then item.name
    when "strata", "strata_ro" then item.strata_label
    when "functions" then item.function_badges.map(&:first).join(" ")
    when "edible" then species&.edible? ? "✓" : nil
    when "native" then species&.is_native_belgium ? "✓" : nil
    when "hardiness" then species&.hardiness.presence
    when "exposure" then Array(species&.exposures).filter_map { |v| facet_label(v) }.join(" · ").presence
    when "water" then species&.watering_need.presence&.to_i
    when "roots" then species&.root_system.presence && I18n.t("plant.vocabulary.root_system.#{species.root_system}", default: species.root_system)
    when "status" then item.status_label
    when "availability"
      entry = @availability_map && @availability_map[item.id]
      entry && NurseryAvailability.status_label(entry.status)
    when "unit_price" then item.unit_price_cents.zero? ? nil : item.unit_price_euros
    when "target_density" then item.target_density&.to_f
    when "spacing" then item.spacing_cm
    when "assigned_area" then slot(item)[:uncalibrated] ? nil : slot(item)[:area].round(1)
    # F1 — la quantité prévue = composition + sujets isolés (`PlantedQuantities`).
    when "assigned_quantity" then @assigned.total_for(item.id)
    else item.public_send(key)
    end
  end

  def slot(item) = @assigned.slot_for(item.id)

  def facet_label(raw)
    key = Plant::Vocabulary.canonical(:exposures, raw)
    key ? Plant::Vocabulary.label(:exposures, key) : raw
  end
end
