module Legacy
  module Plant
    # Phase 7 — `plant_contributors` → Plant::Contributor (global). Idempotent.
    class ContributorImporter < Legacy::Importer
      def legacy_table = "plant_contributors"
      def target_class = ::Plant::Contributor

      private

      def attributes(row)
        {
          name: row[:name].presence,
          avatar_url: row[:avatar_url].to_s,
          lab_id: row[:lab_id],
          joined_at: row[:joined_at] || Time.current
        }.compact
      end

      def match_existing(row)
        return nil if row[:name].blank?
        ::Plant::Contributor.find_by(name: row[:name], lab_id: row[:lab_id])
      end
    end
  end
end
