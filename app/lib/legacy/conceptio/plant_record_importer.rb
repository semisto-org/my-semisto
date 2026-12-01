module Legacy
  module Conceptio
    # 7b.4-V1.x T9 (ISC-533) — `design_plant_records` → `PlantRecord`.
    #
    # 0 ligne dans la base de prod (relevé le 2026-08-11) : le suivi n'a jamais
    # servi dans l'ancienne app. L'importeur existe pour que la chaîne soit
    # JUSTE le jour où des lignes apparaissent.
    class PlantRecordImporter < BaseImporter
      def legacy_table = "design_plant_records"
      def target_class = PlantRecord

      private

      def attributes(row)
        { status: status_for(row), health_score: row[:health_score].to_i.clamp(0, 100),
          notes: row[:notes].presence }.compact
      end

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        # Le marqueur et l'item sont OPTIONNELS : un plant noté sans lien reste
        # une observation valable.
        marker = resolve!(row, fk_column: "marker_id", legacy_table: "design_plant_markers", legacy_id: row[:marker_id])
        item = resolve!(row, fk_column: "palette_item_id", legacy_table: "design_project_palette_items", legacy_id: row[:palette_item_id])

        record = PlantRecord.new(status: attrs[:status] || "alive", health_score: attrs[:health_score] || 100,
                                 notes: attrs[:notes], plant_marker_id: marker&.id, palette_item_id: item&.id,
                                 **timestamp_attributes(row))
        Recording.compose!(bucket: project, creator: creator, recordable: record,
                           title: record.display_name).recordable
      end

      def status_for(row)
        PlantRecord::STATUSES.include?(row[:status].to_s) ? row[:status].to_s : "alive"
      end
    end
  end
end
