module Legacy
  module StrategyArchive
    # Stratégie — `strategy_resource` → Document « Ressource — {titre} »
    # (articles, références). Champs propres aplatis (type, source, étiquettes,
    # épinglage, résumé, contenu).
    class ResourceImporter < BaseImporter
      def legacy_table = "strategy_resources"
      def target_class = Document

      private

      def build_record(_attrs, row)
        compose_document!(row, title: "Ressource — #{row[:title].presence || row[:id]}", body: body_html(row))
      end

      def body_html(row)
        tags = row[:tags]
        tags = (JSON.parse(tags) rescue []) if tags.is_a?(String)
        Flatten.line("Type", row[:resource_type]) +
          Flatten.line("Source", row[:source_url]) +
          Flatten.line("Étiquettes", Array(tags).join(", ")) +
          Flatten.line("Épinglée", ("oui" if row[:pinned])) +
          Flatten.line("Ajoutée par", member_name(row[:created_by_id])) +
          Flatten.paragraphs(row[:summary]) +
          Flatten.paragraphs(row[:content])
      end
    end
  end
end
