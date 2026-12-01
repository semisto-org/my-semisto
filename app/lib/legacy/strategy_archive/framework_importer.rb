module Legacy
  module StrategyArchive
    # Stratégie — `strategy_framework` → Document « Framework — {titre} »
    # (chartes, cadres de gouvernance). Champs propres aplatis ; la délibération
    # liée est consignée en clair (:deliberation_title pré-joint).
    class FrameworkImporter < BaseImporter
      def legacy_table = "strategy_frameworks"
      def target_class = Document

      private

      def build_record(_attrs, row)
        compose_document!(row, title: "Framework — #{row[:title].presence || row[:id]}", body: body_html(row))
      end

      def body_html(row)
        Flatten.line("Type", row[:framework_type]) +
          Flatten.line("Statut legacy", row[:status]) +
          Flatten.line("Version", row[:version]) +
          Flatten.line("Délibération liée", row[:deliberation_title]) +
          Flatten.line("Créé par", member_name(row[:created_by_id])) +
          Flatten.paragraphs(row[:content])
      end
    end
  end
end
