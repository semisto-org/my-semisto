require "csv"

# 7b.4-V1 T4b (ISC-492) — la liste de plantation PAR PATCH : une ligne par
# ligne de composition (patch × specimen × quantité maître), densité et surface
# en nombres. C'est la liste que le chantier imprime ou colle dans un Sheet.
class PlantingExporter
  # #1324 — `crown` : le houppier attendu des plants de la ligne. La liste part
  # au chantier avec le plan imprimé, qui dessine désormais ces couronnes ; sans
  # la colonne, l'espacement se relit sur le dessin sans jamais se chiffrer.
  HEADER_KEYS = %w[patch state common_name latin strata quantity numbers crown density area].freeze

  # F1 — `isolated_markers` : les plants posés HORS patch. Ils partent au
  # chantier comme les autres — une liste de plantation qui les oublie envoie
  # planter un jardin amputé de ses arbres isolés.
  #
  # ISC-567 — `markers_by_patch` : les plants PLACÉS, pour que la liste porte
  # LEURS NUMÉROS. Le plan imprimé numérote chaque plant depuis cette nuit ; sans
  # la même colonne ici, les deux documents qu'on emmène ensemble sur le chantier
  # ne se recoupent pas — on lit « 12 » sur le papier sans pouvoir remonter à sa
  # ligne. Optionnel : une composition non encore placée n'a pas de numéros, et
  # la colonne reste vide plutôt que d'en inventer.
  def initialize(concept:, patches:, items_by_patch:, isolated_markers: [], markers_by_patch: {})
    @concept = concept
    @patches = patches
    @items_by_patch = items_by_patch
    @isolated_markers = isolated_markers
    @markers_by_patch = markers_by_patch
  end

  def filename = "plantation-par-patch"
  def headers = HEADER_KEYS.map { |key| I18n.t("conceptio.editor.planting_export.#{key}") }

  def table = patch_rows + isolated_rows

  # Une ligne par specimen posé isolément, quantité = nombre de plants. Ni
  # densité ni surface : un arbre seul n'en a pas, et inventer un chiffre pour
  # remplir la colonne serait pire que le tiret.
  def isolated_rows
    @isolated_markers.filter_map { |rec| rec.recordable.palette_item&.then { |i| [ i, rec.recordable ] } }
                     .group_by { |item, _| item.id }
                     .map do |_id, paires|
      item = paires.first.first
      markers = paires.map(&:last)
      [ I18n.t("conceptio.editor.dashboard.isolated_row"), nil,
        item.display_name, item.name, item.strata_label, paires.size,
        numbers_label(markers), crowns_label(markers), nil, nil ]
    end.sort_by { |row| row[2].to_s }
  end

  def patch_rows
    @patches.flat_map do |patch_recording|
      patch = patch_recording.recordable
      area = @concept.area_m2_of(patch.normalized_area)
      places = (@markers_by_patch[patch_recording.id] || []).map(&:recordable).group_by(&:palette_item_id)
      (@items_by_patch[patch_recording.id] || []).map do |line_recording|
        line = line_recording.recordable
        item = line.palette_item
        density = area && area.positive? ? (line.quantity / area).round(2) : nil
        [ patch.name, patch.state_label, item.display_name, item.name, item.strata_label,
          line.quantity, numbers_label(places[item.id]), crowns_label(places[item.id]),
          density, area&.round(1) ]
      end
    end
  end

  # « 1–4 » plutôt que « 1, 2, 3, 4 » : une plantation en grille produit des
  # séries continues de quatre-vingt-dix numéros, et une cellule de tableur ne
  # se lit plus. Les trous, eux, se voient — c'est justement ce qu'on cherche
  # quand on compare le papier au terrain.
  def numbers_label(markers)
    nums = Array(markers).filter_map { |m| m.number }.sort.uniq
    return nil if nums.empty?
    nums.slice_when { |a, b| b != a + 1 }
        .map { |serie| serie.size > 2 ? "#{serie.first}–#{serie.last}" : serie.join(", ") }
        .join(", ")
  end

  # #1324 — le houppier attendu d'une LIGNE, en mètres. Un plant porte sa propre
  # valeur ; une ligne en rassemble plusieurs, et elles n'ont aucune raison d'être
  # égales (on élargit le sujet de bord, on resserre ceux du milieu). Une seule
  # valeur sort en NOMBRE — le tableur la calcule ; plusieurs sortent en
  # intervalle « 4.0–6.0 », qui est la vérité du terrain plutôt qu'une moyenne
  # inventée. Aucune valeur saisie : la cellule reste vide, jamais un zéro.
  def crowns_label(markers)
    metres = Array(markers).filter_map { |m| m.diameter_cm }.map { |cm| (cm / 100.0).round(2) }.uniq.sort
    return nil if metres.empty?
    return metres.first if metres.size == 1
    "#{metres.first}–#{metres.last}"
  end

  def to_csv
    CSV.generate do |csv|
      csv << headers
      table.each { |row| csv << row }
    end
  end

  def to_xlsx
    package = Axlsx::Package.new
    package.workbook.add_worksheet(name: I18n.t("conceptio.editor.planting_export.sheet_name")) do |sheet|
      sheet.add_row(headers)
      table.each { |row| sheet.add_row(row) }
    end
    package.to_stream.read
  end
end
