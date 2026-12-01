module Legacy
  module Plant
    # Phase 7 — `plant_species` → Plant::Species (global). Reprend la richesse de
    # la fiche (port, ressources, écosystème, conditions, calendrier, précautions).
    # Le genre est résolu via LegacyRef ; genre présent mais pas encore importé →
    # création DIFFÉRÉE (nil), réparée au rejeu. Fusion par nom latin.
    class SpeciesImporter < Legacy::Importer
      def legacy_table = "plant_species"
      def target_class = ::Plant::Species

      # Colonnes reprises 1:1 du legacy (mêmes noms) — port, statut, ressources,
      # conditions, pollinisation, écosystème, calendrier, précautions.
      COLUMNS = %i[
        latin_name common_names_fr plant_type description
        growth_habit strate successional_role forest_garden_zone
        height_min_cm height_max_cm height_description spread_min_cm spread_max_cm spread_description
        foliage_type foliage_color life_cycle growth_rate root_system lifespan_min_years lifespan_max_years
        origin hardiness native_countries is_native_belgium is_invasive is_drageonnant
        edible_rating medicinal_rating edible_parts resource_parts transformations therapeutic_properties
        exposures soil_types soil_moisture soil_richness soil_ph soil_texture watering_need
        fertility pollination_type pollination_distance_m specific_pollinators
        eco_services_provided eco_services_needed flower_colors
        flowering_months fruiting_months harvest_months pruning_months planting_seasons propagation_methods
        toxicity toxic_elements allelopathy additional_notes audited_at
      ].freeze

      private

      def attributes(row)
        COLUMNS.each_with_object({}) do |col, h|
          h[col] = row[col] if row.key?(col) && !row[col].nil?
        end
      end

      def build_record(attrs, row)
        if row[:genus_id].present?
          genus = resolve!(row, fk_column: "genus_id", legacy_table: "plant_genera", legacy_id: row[:genus_id])
          return nil unless genus # genre pas encore importé → différé (réparé au rejeu)
          attrs = attrs.merge(genus: genus)
        end
        ::Plant::Species.new(attrs)
      end

      def match_existing(row)
        return nil if row[:latin_name].blank?
        ::Plant::Species.where("LOWER(latin_name) = ?", row[:latin_name].to_s.downcase).first
      end
    end
  end
end
