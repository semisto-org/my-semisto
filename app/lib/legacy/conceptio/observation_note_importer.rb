module Legacy
  module Conceptio
    # 7b.4-V1.x T2 (ISC-517) — `design_observation_notes` → `ObservationNote`.
    #
    # Une note sans corps n'a rien à dire : elle est skippée (le modèle la
    # refuserait). Une note à demi-coordonnée est importée SANS coordonnées
    # plutôt que perdue — le texte vaut plus que le point.
    class ObservationNoteImporter < BaseImporter
      def legacy_table = "design_observation_notes"
      def target_class = ObservationNote

      private

      def attributes(row) = {}

      def build_record(_attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project
        return nil if row[:body].blank?

        located = row[:latitude].present? && row[:longitude].present?
        Recording.compose!(
          bucket: project, creator: creator,
          recordable: ObservationNote.new(
            body: row[:body],
            captured_at: row[:captured_at].presence,
            latitude: located ? row[:latitude] : nil,
            longitude: located ? row[:longitude] : nil,
            **timestamp_attributes(row)
          ),
          title: row[:body].to_s.truncate(60)
        ).recordable
      end
    end
  end
end
