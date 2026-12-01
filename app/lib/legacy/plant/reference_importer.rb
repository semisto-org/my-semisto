module Legacy
  module Plant
    # Phase 7 — `plant_references` → Plant::Reference (annexe polymorphe).
    class ReferenceImporter < Legacy::Importer
      include TargetResolution

      def legacy_table = "plant_references"
      def target_class = ::Plant::Reference

      private

      def attributes(row)
        {
          reference_type: row[:reference_type].presence,
          title: row[:title].presence,
          url: row[:url].presence,
          source: row[:source].to_s
        }.compact
      end

      def build_record(attrs, row)
        target = resolve_target(row)
        return nil unless target
        ::Plant::Reference.new(attrs.merge(target: target))
      end
    end
  end
end
