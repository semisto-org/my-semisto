module Legacy
  module Plant
    # Phase 7 — `plant_varieties` → Plant::Variety (global). Espèce résolue via
    # LegacyRef ; espèce présente mais pas encore importée → différé (réparé au
    # rejeu). Pas de fusion (une variété = une ligne legacy).
    class VarietyImporter < Legacy::Importer
      def legacy_table = "plant_varieties"
      def target_class = ::Plant::Variety

      COLUMNS = %i[
        latin_name common_names_fr description taste_rating productivity fruit_size
        storage_life maturity disease_resistance fertility juice_quality
        characteristics labels additional_notes audited_at
      ].freeze

      private

      def attributes(row)
        COLUMNS.each_with_object({}) do |col, h|
          h[col] = row[col] if row.key?(col) && !row[col].nil?
        end
      end

      def build_record(attrs, row)
        if row[:species_id].present?
          species = resolve!(row, fk_column: "species_id", legacy_table: "plant_species", legacy_id: row[:species_id])
          return nil unless species
          attrs = attrs.merge(species: species)
        end
        ::Plant::Variety.new(attrs)
      end
    end
  end
end
