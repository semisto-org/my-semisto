module Legacy
  module Conceptio
    # 7b.4-V1.x T4 (ISC-519, D8) — `design_client_contributions` → les réponses
    # du porteur DANS l'analyse de site (section « Observations du porteur »).
    #
    # RÉALITÉ DU SNAPSHOT PROD : 35 lignes, toutes VIDES (`{}` / `[]` sur les
    # trois colonnes). L'importeur existe pour la correction, pas pour le volume :
    # une ligne sans contenu ne crée rien du tout — pas même une analyse vide.
    #
    # Les trois colonnes legacy portent des formes libres (questionnaire, liste
    # de souhaits, journal de plantes) : elles sont aplaties en texte lisible
    # plutôt que réécrites dans un schéma qu'elles n'ont jamais eu.
    class ClientContributionImporter < BaseImporter
      CONTENT_KEYS = %i[terrain wishlist journal].freeze

      def legacy_table = "design_client_contributions"
      def target_class = SiteAnalysis

      private

      def attributes(row)
        { terrain: flatten(row[:terrain_questionnaire]), wishlist: flatten(row[:wishlist]),
          journal: flatten(row[:plant_journal]) }.compact
      end

      def build_record(attrs, row)
        # ATTENTION : `attrs` porte AUSSI les timestamps legacy (l'importeur de
        # base les fusionne) — tester `attrs.values.all?(&:blank?)` serait
        # toujours faux et créerait 35 analyses vides. On ne regarde que le
        # contenu du porteur.
        return nil if CONTENT_KEYS.none? { |key| attrs[key].present? }

        project = resolve_project(row, row[:project_id])
        return nil unless project

        analysis = existing_analysis(project) || compose_analysis(project)
        analysis.write_field("client_observations", "expectations", attrs[:terrain]) if attrs[:terrain].present?
        analysis.write_field("client_observations", "wishlist", attrs[:wishlist]) if attrs[:wishlist].present?
        analysis.write_field("client_observations", "uses", attrs[:journal]) if attrs[:journal].present?
        analysis
      end

      def existing_analysis(project)
        project.recordings.active.where(recordable_type: "SiteAnalysis").order(:id).first&.recordable
      end

      def compose_analysis(project)
        Recording.compose!(bucket: project, creator: creator, recordable: SiteAnalysis.new,
                           title: I18n.t("conceptio.analysis.site_analysis.title")).recordable
      end

      # Une forme libre (Hash, Array, chaîne JSON) devient du texte lisible :
      # « clé : valeur » par ligne, ou une puce par élément. Le contenu survit
      # même quand sa structure n'a jamais été spécifiée.
      def flatten(value)
        parsed = value.is_a?(String) ? (JSON.parse(value) rescue value) : value
        case parsed
        when Hash then parsed.reject { |_, v| v.blank? }.map { |k, v| "#{k} : #{flatten(v)}" }.join("\n")
        when Array then parsed.reject(&:blank?).map { |v| "· #{flatten(v)}" }.join("\n")
        else parsed.to_s.strip
        end
      end
    end
  end
end
