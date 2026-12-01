module Legacy
  module Conceptio
    # 7b.4-V1.x T2 (ISC-517) — `design_methodology_items` → `MethodologyItem`.
    #
    # La trame a été portée à l'identique (`DesignMethodology`, mêmes `node_key`,
    # même VERSION) : l'import retombe donc sur ses pieds sans table de
    # correspondance. Un `node_key` inconnu de la trame (déprécié depuis) est
    # SKIPPÉ et compté — jamais posé en base, où il rendrait l'item invalide.
    class MethodologyItemImporter < BaseImporter
      def legacy_table = "design_methodology_items"
      def target_class = MethodologyItem

      attr_reader :unknown_nodes

      def initialize(hub:, creator:)
        @unknown_nodes = []
        super
      end

      private

      def attributes(row)
        { status: status_for(row), notes: row[:notes].presence }.compact
      end

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        node_key = row[:node_key].to_s
        unless DesignMethodology.valid_node_key?(node_key)
          @unknown_nodes << node_key
          return nil
        end

        Recording.compose!(
          bucket: project, creator: creator,
          recordable: MethodologyItem.new(node_key: node_key, status: attrs[:status] || "todo",
                                          notes: attrs[:notes], **timestamp_attributes(row)),
          title: DesignMethodology.label_for(node_key)
        ).recordable
      end

      # Le legacy ne connaît que `todo` / `done` — tout le reste retombe sur
      # `todo` plutôt que de faire échouer la ligne.
      def status_for(row)
        MethodologyItem::STATUSES.include?(row[:status].to_s) ? row[:status].to_s : "todo"
      end
    end
  end
end
