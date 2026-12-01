module Legacy
  module StrategyArchive
    # Stratégie — `strategy_proposal` → Document « Proposition — {délibération} »
    # (le legacy est 1:1 avec sa délibération, index unique — le titre vient du
    # :deliberation_title pré-joint par l'extracteur).
    #
    # Tables enfants APLATIES DANS le document (Q4) :
    #   strategy_proposal_versions → historique intégral (v1..vN, contenus datés)
    #   strategy_reactions         → « Positions » (nom — position — argumentaire)
    class ProposalImporter < BaseImporter
      def initialize(hub:, creator:, project:, parent:, versions: {}, reactions: {})
        @versions = versions
        @reactions = reactions
        super(hub: hub, creator: creator, project: project, parent: parent)
      end

      def legacy_table = "strategy_proposals"
      def target_class = Document

      private

      def build_record(_attrs, row)
        title = "Proposition — #{row[:deliberation_title].presence || "délibération ##{row[:deliberation_id]}"}"
        compose_document!(row, title: title, body: body_html(row))
      end

      def body_html(row)
        Flatten.line("Délibération", row[:deliberation_title]) +
          Flatten.line("Auteur", member_name(row[:author_id])) +
          Flatten.line("Version courante", row[:version]) +
          Flatten.paragraphs(row[:content]) +
          versions_html(row) +
          reactions_html(row)
      end

      def versions_html(row)
        versions = Array(@versions[row[:id]]).sort_by { |v| v[:version].to_i }
        return "" if versions.empty?

        heading("Historique des versions (#{versions.size})") + versions.map { |v|
          "<p><strong>v#{Flatten.h(v[:version])}#{" — #{Flatten.h(date(v[:created_at]))}" if v[:created_at].present?}</strong></p>" +
            Flatten.paragraphs(v[:content])
        }.join
      end

      def reactions_html(row)
        reactions = Array(@reactions[row[:id]])
        return "" if reactions.empty?

        heading("Positions (#{reactions.size})") + reactions.map { |r|
          Flatten.line(member_name(r[:member_id]) || "Position",
                       [ r[:position], r[:rationale] ].map { |v| v.to_s.strip }.reject(&:blank?).join(" — "))
        }.join
      end
    end
  end
end
