module Legacy
  module Conceptio
    # 7b.4-V1.x T2 (ISC-517) — `design_soil_samples` → `SoilSample`.
    #
    # Le drapeau polluant traverse l'import intact : c'est la donnée qui peut
    # arrêter un projet nourricier. Une profondeur hors bornes (saisie libre
    # legacy) est importée SANS profondeur plutôt que de faire échouer la ligne.
    class SoilSampleImporter < BaseImporter
      def legacy_table = "design_soil_samples"
      def target_class = SoilSample

      private

      def attributes(row)
        { results: normalize(row[:results]), lab_status: status_for(row) }.compact
      end

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        Recording.compose!(
          bucket: project, creator: creator,
          recordable: SoilSample.new(
            depth_cm: plausible_depth(row[:depth_cm]),
            lab_status: attrs[:lab_status] || "pending",
            location_label: row[:location_label].presence,
            pollutant_flag: row[:pollutant_flag] || false,
            results: attrs[:results] || {},
            **timestamp_attributes(row)
          ),
          title: title_for(row)
        ).recordable
      end

      def status_for(row)
        SoilSample::LAB_STATUSES.include?(row[:lab_status].to_s) ? row[:lab_status].to_s : "pending"
      end

      def plausible_depth(value)
        depth = value.to_i
        depth.positive? && depth <= 500 ? depth : nil
      end

      def title_for(row)
        label = row[:location_label].presence || I18n.t("conceptio.analysis.soil.untitled")
        row[:depth_cm].present? ? "#{label} · #{row[:depth_cm]} cm" : label
      end

      def normalize(value)
        parsed = value.is_a?(String) ? (JSON.parse(value) rescue nil) : value
        parsed.is_a?(Hash) ? parsed.transform_values(&:to_s) : {}
      end
    end
  end
end
