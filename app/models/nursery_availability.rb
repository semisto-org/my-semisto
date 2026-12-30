# 7b.4-V1 T8a (ISC-506, D6) — la dispo pépinière EN LECTURE : par variété,
# depuis les lots Nurserio du hub (lots de la variété, sinon lots de l'espèce
# sans variété précisée). Aucun automatisme, aucune écriture — et la FRAÎCHEUR
# est toujours portée (la crainte de François : un stock silencieusement périmé).
class NurseryAvailability
  # V1.x T7 (ISC-528) — `price_cents` rejoint l'entrée : la règle « prix changé »
  # compare le prix SAISI dans la palette au prix courant du lot. Sans lui, elle
  # n'aurait rien à comparer. nil quand aucun lot disponible ne porte de prix.
  Entry = Data.define(:status, :quantity, :fresh_at, :price_cents) do # status : in_stock / on_order / out
    # `price_cents` optionnel : tous les appelants d'avant T7 ignorent le prix,
    # et un lot peut n'en porter aucun.
    def initialize(status:, quantity:, fresh_at:, price_cents: nil)
      super
    end
  end

  # {palette_item_id => Entry} — un item non rattaché ou sans aucun lot connu
  # est ABSENT de la map (« — », jamais une fausse rupture).
  def self.for(palette_items, hub:)
    items = palette_items.select { |item| item.variety_id || item.species_id }
    return {} if items.empty?

    by_variety = for_varieties(items.filter_map(&:variety).uniq, hub: hub)
    # VAGUE DEVIS — un specimen rattaché à une ESPÈCE SEULE a lui aussi une
    # dispo (et donc un prix) : les lots qui ne nomment pas de cultivar sont
    # exactement les siens. Sans ce second chemin, le prix pépinière ne
    # s'appliquait qu'aux specimens rattachés à un cultivar — une minorité — et
    # la règle « prix du lot × 1,5 » restait lettre morte pour tous les autres.
    # C'est le pendant du repli que `for_varieties` fait déjà pour ses lots.
    single_species = items.reject(&:variety_id).filter_map(&:species_id).uniq
    by_species = single_species.any? ? for_species(single_species, hub: hub) : {}

    items.each_with_object({}) do |item, map|
      entry = item.variety_id ? by_variety[item.variety_id] : by_species[item.species_id]
      map[item.id] = entry if entry
    end
  end

  # {species_id => Entry} — les lots d'une espèce SANS cultivar nommé.
  def self.for_species(species_ids, hub:)
    batches = Nursery::StockBatch.kept.joins(:site).where(nursery_sites: { hub_id: hub.id })
                              .where(variety_id: nil, species_id: species_ids)
                              .where.not(status: "archived").to_a
    batches.group_by(&:species_id).transform_values { |candidates| entry_for(candidates) }
  end

  # {variety_id => Entry} — la forme que consomme le drawer pépinière.
  def self.for_varieties(varieties, hub:)
    return {} if varieties.empty?
    variety_ids = varieties.map(&:id)
    species_ids = varieties.filter_map(&:species_id).uniq

    batches = Nursery::StockBatch.kept.joins(:site).where(nursery_sites: { hub_id: hub.id })
                              .where("variety_id IN (:v) OR (variety_id IS NULL AND species_id IN (:s))",
                                     v: variety_ids, s: species_ids.presence || [ 0 ])
                              .where.not(status: "archived").to_a
    lots_by_variety = batches.group_by(&:variety_id)
    lots_by_species = batches.select { |l| l.variety_id.nil? }.group_by(&:species_id)

    varieties.each_with_object({}) do |variety, map|
      candidates = Array(lots_by_variety[variety.id]) + Array(lots_by_species[variety.species_id])
      next if candidates.empty?
      map[variety.id] = entry_for(candidates)
    end
  end

  def self.entry_for(batches)
    fresh_at = batches.map(&:updated_at).max
    in_stock = batches.select { |l| l.status == "available" && l.available_quantity.to_i.positive? }
    if in_stock.any?
      # Le prix de référence est le MOINS CHER des lots disponibles : c'est celui
      # qu'on paierait en commandant aujourd'hui.
      price = in_stock.filter_map { |l| l.price_cents&.to_i }.min
      return Entry.new(status: "in_stock", quantity: in_stock.sum { |l| l.available_quantity.to_i },
                       fresh_at: fresh_at, price_cents: price)
    end
    return Entry.new(status: "on_order", quantity: 0, fresh_at: fresh_at, price_cents: nil) if batches.any? { |l| l.status == "in_production" }
    Entry.new(status: "out", quantity: 0, fresh_at: fresh_at, price_cents: nil)
  end

  def self.status_label(status) = I18n.t("conceptio.editor.availability.#{status}", default: status)
end
