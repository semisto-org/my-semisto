module Legacy
  module Plant
    # Phase 7 — `plant_genera` → Plant::Genus (global). Idempotent (LegacyRef) +
    # fusion par nom latin (la donnée vivante fait foi).
    class GenusImporter < Legacy::Importer
      def legacy_table = "plant_genera"
      def target_class = ::Plant::Genus

      private

      def attributes(row)
        {
          latin_name: row[:latin_name].presence,
          common_name: row[:common_name].to_s,
          description: row[:description].to_s,
          wikipedia_url: row[:wikipedia_url].to_s,
          audited_at: row[:audited_at]
        }.compact
      end

      def match_existing(row)
        return nil if row[:latin_name].blank?
        ::Plant::Genus.where("LOWER(latin_name) = ?", row[:latin_name].to_s.downcase).first
      end
    end
  end
end
