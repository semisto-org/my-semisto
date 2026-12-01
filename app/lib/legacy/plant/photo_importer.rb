module Legacy
  module Plant
    # Phase 7 — `plant_photos` → Plant::Photo (annexe polymorphe). L'image legacy
    # est une URL externe (conservée dans `url`) ; l'attachement ActiveStorage est
    # réservé aux nouveaux ajouts via l'UI. Contributeur résolu via LegacyRef (opt).
    class PhotoImporter < Legacy::Importer
      include TargetResolution

      def legacy_table = "plant_photos"
      def target_class = ::Plant::Photo

      private

      def attributes(row)
        {
          url: row[:url].to_s,
          caption: row[:caption].to_s,
          role: row[:role].presence,
          license: row[:license],
          attribution_author: row[:attribution_author],
          source_platform: row[:source_platform]
        }.compact
      end

      def build_record(attrs, row)
        target = resolve_target(row)
        return nil unless target
        ::Plant::Photo.new(attrs.merge(target: target, contributor: resolve_contributor(row)))
      end
    end
  end
end
