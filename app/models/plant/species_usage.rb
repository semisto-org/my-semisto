module Plant
  # Combien de fois une espèce SERT dans Semisto : dans les palettes des membres,
  # dans les palettes des projets de design, en stock à la pépinière, en terre
  # (spécimens). C'est l'ordre de relecture de la migration vers le Designer
  # (refonte, étape 7) : on vérifie d'abord les plantes qu'on utilise vraiment.
  #
  # Une requête groupée par table, pour une page entière d'espèces — jamais une
  # par fiche.
  module SpeciesUsage
    SOURCES = {
      "palettes" => -> { ::Plant::PaletteEntry },
      "design_palettes" => -> { ::PaletteItem },
      "stock_batches" => -> { ::Nursery::StockBatch },
      "specimens" => -> { ::Plant::Specimen }
    }.freeze

    def self.for(species_ids)
      ids = Array(species_ids).compact
      counts = SOURCES.transform_values { |model| model.call.where(species_id: ids).group(:species_id).count }
      ids.index_with do |id|
        usage = counts.transform_values { |by_species| by_species.fetch(id, 0) }
        usage.merge("total" => usage.values.sum)
      end
    end
  end
end
