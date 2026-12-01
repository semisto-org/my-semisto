module Legacy
  module Conceptio
    # 7b.4-V1.x T2 (ISC-517) — `design_site_analyses` → `SiteAnalysis` (recordable).
    #
    # Le legacy porte UNE COLONNE JSONB PAR SECTION ; la V1.x porte un seul JSONB
    # `sections` dont la trame vit dans `SiteAnalysisSections`. Le mapping est
    # explicite (trois colonnes ont changé de nom en chemin) :
    #   vegetation ← vegetation (le legacy expose `biodiversity` en lecture)
    #   buildings  ← buildings  (exposé `built_environment`)
    #   access     ← access_data
    # `client_observations` rejoint la 12e section ; `water_access` reste un
    # booléen à part ; `client_photos` / `client_usage_map` ne sont pas des
    # sections de texte — conservés tels quels sous des clés dédiées pour ne rien
    # perdre (D8 les reprendra avec les contributions du porteur).
    class SiteAnalysisImporter < BaseImporter
      COLUMN_TO_SECTION = {
        climate: "climate", microclimate: "microclimate", geomorphology: "geomorphology",
        water: "water", soil: "soil", vegetation: "vegetation", buildings: "buildings",
        access_data: "access", zoning: "zoning", aesthetics: "aesthetics",
        socio_economic: "socio_economic", client_observations: "client_observations"
      }.freeze

      def legacy_table = "design_site_analyses"
      def target_class = SiteAnalysis

      private

      # Rejeu : on ne remplit que le vide (la prod vivante fait foi) — `enrich`
      # de Legacy::Importer s'en charge sur `sections` et `water_access`.
      def attributes(row)
        { sections: sections_from(row), water_access: row[:water_access] }.compact
      end

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        Recording.compose!(
          bucket: project, creator: creator,
          recordable: SiteAnalysis.new(sections: attrs[:sections] || {}, water_access: attrs[:water_access],
                                       **timestamp_attributes(row)),
          title: I18n.t("conceptio.analysis.site_analysis.title")
        ).recordable
      end

      # Les valeurs legacy sont des Hash de champs (parfois des chaînes JSON,
      # selon le driver) ; on normalise en Hash de chaînes, sans jeter les clés
      # inconnues — un champ que la V1.x n'affiche pas reste dans la donnée.
      def sections_from(row)
        sections = COLUMN_TO_SECTION.each_with_object({}) do |(column, key), acc|
          value = normalize_hash(row[column])
          acc[key] = value if value.present?
        end
        # Ni des sections ni du texte : deux collections du porteur, conservées
        # à l'écart pour que D8 les retrouve (M6 — jamais de perte silencieuse).
        photos = normalize_array(row[:client_photos])
        usage_map = normalize_array(row[:client_usage_map])
        sections["legacy_client_photos"] = photos if photos.present?
        sections["legacy_client_usage_map"] = usage_map if usage_map.present?
        sections
      end

      def normalize_hash(value)
        parsed = value.is_a?(String) ? (JSON.parse(value) rescue nil) : value
        return {} unless parsed.is_a?(Hash)
        parsed.transform_values { |v| v.is_a?(String) || v.is_a?(Array) ? v : v.to_s }
      end

      def normalize_array(value)
        parsed = value.is_a?(String) ? (JSON.parse(value) rescue nil) : value
        parsed.is_a?(Array) ? parsed : []
      end
    end
  end
end
