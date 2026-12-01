module Legacy
  module StrategyArchive
    # Stratégie — `strategy_deliberation` → Document « Délibération — {titre} ».
    #
    # Tables enfants APLATIES DANS le document (Q4) :
    #   strategy_deliberation_deciders  → ligne « Décideurs » (noms)
    #   strategy_deliberation_comments  → fil chronologique aplati (auteur, date,
    #                                     phase, « (réponse) » si parent_id — la
    #                                     profondeur de fil n'est pas reconstruite)
    #   strategy_comment_reactions      → ligne « Réactions » sous chaque
    #                                     commentaire (emoji + nom)
    #
    # Champs propres : statut, jalons (ouverte/vote/échéance/décidée), créatrice,
    # contexte, issue. NB : le blob orphelin Strategy::Deliberation du snapshot
    # (1 pièce jointe) relève du ré-attachement C1, pas de ce corps.
    class DeliberationImporter < BaseImporter
      def initialize(hub:, creator:, project:, parent:, comments: {}, deciders: {}, comment_reactions: {})
        @comments = comments
        @deciders = deciders
        @comment_reactions = comment_reactions
        super(hub: hub, creator: creator, project: project, parent: parent)
      end

      def legacy_table = "strategy_deliberations"
      def target_class = Document

      private

      def build_record(_attrs, row)
        compose_document!(row, title: "Délibération — #{row[:title].presence || row[:id]}", body: body_html(row))
      end

      def body_html(row)
        Flatten.line("Statut legacy", row[:status]) +
          Flatten.line("Créée par", member_name(row[:created_by_id])) +
          Flatten.line("Ouverte le", date(row[:opened_at])) +
          Flatten.line("Vote lancé le", date(row[:voting_started_at])) +
          Flatten.line("Échéance de vote", date(row[:voting_deadline])) +
          Flatten.line("Décidée le", date(row[:decided_at])) +
          Flatten.line("Décideurs", decider_names(row)) +
          section("Contexte", row[:context]) +
          section("Issue", row[:outcome]) +
          comments_html(row)
      end

      def section(title, text)
        text.to_s.strip.empty? ? "" : heading(title) + Flatten.paragraphs(text)
      end

      def decider_names(row)
        Array(@deciders[row[:id]]).map { |d| member_name(d[:member_id]) }.compact.join(", ")
      end

      def comments_html(row)
        comments = Array(@comments[row[:id]]).sort_by { |c| [ c[:created_at] || Time.at(0), c[:id] ] }
        return "" if comments.empty?

        heading("Commentaires (#{comments.size})") + comments.map { |c|
          author = [ member_name(c[:author_id]), date(c[:created_at]) ].compact.join(" — ")
          marker = c[:parent_id].present? ? " (réponse)" : ""
          phase = c[:phase_at_creation].present? ? " · phase #{c[:phase_at_creation]}" : ""
          "<p><strong>#{Flatten.h(author)}#{Flatten.h(phase)}#{marker}</strong></p>" +
            Flatten.paragraphs(c[:content]) +
            Flatten.line("Réactions", reaction_summary(c))
        }.join
      end

      def reaction_summary(comment)
        Array(@comment_reactions[comment[:id]])
          .map { |r| "#{r[:emoji]} #{member_name(r[:member_id])}" }.join(", ")
      end
    end
  end
end
