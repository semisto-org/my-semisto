module Legacy
  module Plant
    # Phase 7 — `plant_notes` → Plant::Note (annexe polymorphe).
    class NoteImporter < Legacy::Importer
      include TargetResolution

      def legacy_table = "plant_notes"
      def target_class = ::Plant::Note

      private

      def attributes(row)
        { content: row[:content].presence, language: row[:language].presence || "fr" }.compact
      end

      def build_record(attrs, row)
        target = resolve_target(row)
        return nil unless target
        ::Plant::Note.new(attrs.merge(target: target, contributor: resolve_contributor(row)))
      end
    end
  end
end
