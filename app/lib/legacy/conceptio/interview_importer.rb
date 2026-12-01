module Legacy
  module Conceptio
    # 7b.4-V1.x T2 (ISC-517) — `design_interviews` → `Interview` (recordable),
    # une par projet (garde de spine). Les réponses legacy sont un JSONB libre :
    # on les reprend TELLES QUELLES, y compris les clés que la trame V1.x
    # n'affiche pas — perdre une réponse d'entrevue serait perdre la parole du
    # porteur. Les clés connues s'affichent, les autres restent dans la donnée.
    class InterviewImporter < BaseImporter
      def legacy_table = "design_interviews"
      def target_class = Interview

      private

      def attributes(row)
        { responses: normalize(row[:responses]), notes: row[:notes].presence }.compact
      end

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        Recording.compose!(
          bucket: project, creator: creator,
          recordable: Interview.new(responses: attrs[:responses] || {}, notes: attrs[:notes],
                                    **timestamp_attributes(row)),
          title: I18n.t("conceptio.analysis.interview.title")
        ).recordable
      end

      def normalize(value)
        parsed = value.is_a?(String) ? (JSON.parse(value) rescue nil) : value
        parsed.is_a?(Hash) ? parsed.transform_values { |v| v.is_a?(String) ? v : v.to_s } : {}
      end
    end
  end
end
