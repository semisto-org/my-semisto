module Legacy
  module Conceptio
    # 7b.4-V1.x T9 (ISC-533) — `design_follow_up_visits` → `FollowUpVisit`.
    class FollowUpVisitImporter < BaseImporter
      def legacy_table = "design_follow_up_visits"
      def target_class = FollowUpVisit

      private

      def attributes(row) = { notes: row[:notes].presence }.compact

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project
        return nil if row[:date].blank?

        entry = FollowUpVisit.new(happened_on: row[:date], kind: kind_for(row), notes: attrs[:notes],
                                  **timestamp_attributes(row))
        Recording.compose!(bucket: project, creator: creator, recordable: entry, title: entry.kind_label).recordable
      end

      def kind_for(row)
        FollowUpVisit::KINDS.include?(row[:visit_type].to_s) ? row[:visit_type].to_s : "seasonal"
      end
    end
  end
end
