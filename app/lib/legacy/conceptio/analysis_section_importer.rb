module Legacy
  module Conceptio
    # 7b.4-V1.x T2 (ISC-517) — `design_analysis_sections` → les DONNÉES du nœud
    # de méthodologie correspondant (`methodology_items.data`).
    #
    # Le legacy stocke ces formulaires libres dans une table à part, clée par le
    # même `node_key` que la méthodologie. En V1.x ils rejoignent leur point de
    # trame : une donnée d'analyse sans son point de méthode est une donnée sans
    # contexte. Le nœud est créé s'il n'existe pas encore (statut `todo` — une
    # donnée saisie ne prouve pas que le point est terminé).
    class AnalysisSectionImporter < BaseImporter
      def legacy_table = "design_analysis_sections"
      def target_class = MethodologyItem

      attr_reader :unknown_nodes

      def initialize(hub:, creator:)
        @unknown_nodes = []
        super
      end

      private

      def attributes(row) = { data: normalize(row[:data]) }

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        node_key = row[:node_key].to_s
        unless DesignMethodology.valid_node_key?(node_key)
          @unknown_nodes << node_key
          return nil
        end

        # Le nœud existe peut-être déjà (importé par MethodologyItemImporter, ou
        # coché à la main) : on l'enrichit au lieu d'en poser un second, que la
        # spine refuserait de toute façon.
        existing = existing_item(project, node_key)
        return existing.tap { |item| item.update!(data: attrs[:data]) if item.data.blank? } if existing

        Recording.compose!(
          bucket: project, creator: creator,
          recordable: MethodologyItem.new(node_key: node_key, status: "todo", data: attrs[:data],
                                          **timestamp_attributes(row)),
          title: DesignMethodology.label_for(node_key)
        ).recordable
      end

      def existing_item(project, node_key)
        project.recordings.active.where(recordable_type: "MethodologyItem")
               .preload(:recordable).map(&:recordable)
               .find { |item| item.node_key == node_key }
      end

      def normalize(value)
        parsed = value.is_a?(String) ? (JSON.parse(value) rescue nil) : value
        parsed.is_a?(Hash) ? parsed : {}
      end
    end
  end
end
