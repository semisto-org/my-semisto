module Legacy
  module StrategyArchive
    # Stratégie — `strategy_axis` → Document « Axe — {titre} » (axes OKR).
    #
    # Table enfant APLATIE DANS le document (Q4) :
    #   strategy_key_results → « Résultats clés » (titre — métrique : courant /
    #   cible (statut)), dans l'ordre position legacy.
    class AxisImporter < BaseImporter
      def initialize(hub:, creator:, project:, parent:, key_results: {})
        @key_results = key_results
        super(hub: hub, creator: creator, project: project, parent: parent)
      end

      def legacy_table = "strategy_axes"
      def target_class = Document

      private

      def build_record(_attrs, row)
        compose_document!(row, title: "Axe — #{row[:title].presence || row[:id]}", body: body_html(row))
      end

      def body_html(row)
        Flatten.line("Statut legacy", row[:status]) +
          Flatten.line("Année cible", row[:target_year]) +
          Flatten.line("Progression", ("#{row[:progress]} %" if row[:progress].present?)) +
          Flatten.line("Créé par", member_name(row[:created_by_id])) +
          Flatten.paragraphs(row[:description]) +
          key_results_html(row)
      end

      def key_results_html(row)
        krs = Array(@key_results[row[:id]])
        return "" if krs.empty?

        heading("Résultats clés (#{krs.size})") + krs.map { |kr|
          metric = [ kr[:metric_type], ("#{kr[:current_value]} / #{kr[:target_value]}" if kr[:target_value].present?),
                     kr[:status] ].map { |v| v.to_s.strip }.reject(&:blank?).join(" · ")
          Flatten.line(kr[:title].presence || "Résultat clé", metric)
        }.join
      end
    end
  end
end
