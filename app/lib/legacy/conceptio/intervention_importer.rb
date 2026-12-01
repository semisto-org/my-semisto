module Legacy
  module Conceptio
    # 7b.4-V1.x T9 (ISC-533) — `design_interventions` → `Intervention`.
    class InterventionImporter < BaseImporter
      def legacy_table = "design_interventions"
      def target_class = Intervention

      private

      def attributes(row) = { notes: row[:notes].presence }.compact

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project
        return nil if row[:date].blank?

        record = resolve!(row, fk_column: "plant_record_id", legacy_table: "design_plant_records", legacy_id: row[:plant_record_id])
        entry = Intervention.new(happened_on: row[:date], kind: kind_for(row), notes: attrs[:notes],
                                 plant_record_id: record&.id, **timestamp_attributes(row))
        Recording.compose!(bucket: project, creator: creator, recordable: entry, title: entry.kind_label).recordable
      end

      # Le legacy saisit le type en texte libre : ce qu'on ne reconnaît pas
      # devient « Autre » plutôt que de faire échouer la ligne.
      def kind_for(row)
        Intervention::KINDS.include?(row[:intervention_type].to_s) ? row[:intervention_type].to_s : "other"
      end
    end
  end
end
