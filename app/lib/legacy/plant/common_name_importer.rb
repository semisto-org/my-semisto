module Legacy
  module Plant
    # Phase 7 — `plant_common_names` → Plant::CommonName (annexe polymorphe).
    # Cible (genus|species|variety) résolue via LegacyRef ; non résolue → différé.
    class CommonNameImporter < Legacy::Importer
      include TargetResolution

      def legacy_table = "plant_common_names"
      def target_class = ::Plant::CommonName

      private

      def attributes(row)
        { language: row[:language].presence || "fr", name: row[:name].presence }.compact
      end

      def build_record(attrs, row)
        target = resolve_target(row)
        return nil unless target
        ::Plant::CommonName.new(attrs.merge(target: target))
      end
    end
  end
end
