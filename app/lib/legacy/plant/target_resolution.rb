module Legacy
  module Plant
    # Phase 7 — résout la cible polymorphe d'une annexe legacy (nom commun,
    # référence, photo, note). Le `target_type` legacy (genus|species|variety, ou
    # une forme "Plant::Species") est mappé vers sa table legacy, puis résolu vers
    # le NOUVEL enregistrement via LegacyRef. Cible non encore importée → nil
    # (création différée, réparée au rejeu — le propre de l'étrangleur).
    module TargetResolution
      LEGACY_TABLES = {
        "genus" => "plant_genera", "species" => "plant_species", "variety" => "plant_varieties"
      }.freeze

      private

      def resolve_target(row)
        kind = normalize_target_type(row[:target_type])
        legacy_table = LEGACY_TABLES[kind]
        return nil if legacy_table.nil?
        resolve!(row, fk_column: "target_id", legacy_table: legacy_table, legacy_id: row[:target_id])
      end

      def resolve_contributor(row)
        return nil if row[:contributor_id].blank?
        LegacyRef.for("plant_contributors", row[:contributor_id])&.new_record
      end

      def normalize_target_type(value)
        v = value.to_s.downcase
        return "genus"   if v.include?("genus") || v.include?("genera")
        return "variety" if v.include?("variet")
        return "species" if v.include?("species") || v.include?("specie")
        v
      end
    end
  end
end
