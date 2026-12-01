module Legacy
  module Conceptio
    # T9 (ISC-508) — `design/annotation` → Comment sur le Document importé.
    #
    # RÉALITÉ LEGACY : l'ancienne app VALIDE `document_id` presence — une
    # annotation est un retour (équipe ou porteur) ancré sur un document du
    # projet, jamais sur le plan. La cible V1 qui ne perd aucun contenu est donc
    # le fil de commentaires spine du Document correspondant (LegacyRef), pas
    # l'Annotation de scène (T7) qui vit sur le Concept.
    #
    # Colonnes legacy consommées :
    #   content     → corps du commentaire (texte → riche)
    #   author_*    → author_type `team` : auteur réel via LegacyRef members →
    #                 User ; sinon (client, ou membre non résolu) : creator
    #                 d'import + ligne d'attribution « — {author_name} (porteur) »
    #                 dans le corps (le fil reste fidèle sans compte fantôme)
    #   resolved    → ligne de statut « (résolue) » dans le corps
    #   document_id → Document (via LegacyRef, FK requise — non résolu → différé)
    #
    # PERDUES (rapport de PR) : x/y — la position SUR le document (overlay du
    # prototype) n'a pas d'équivalent V1 ; le contenu, l'auteur et le statut
    # survivent dans le fil.
    class AnnotationImporter < BaseImporter
      def legacy_table = "design_annotations"
      def target_class = Comment

      private

      # Rien d'enrichissable : le corps est posé à la création, la prod vivante
      # fait foi ensuite.
      def attributes(_row) = {}

      def build_record(_attrs, row)
        document = resolve!(row, fk_column: "document_id",
                            legacy_table: "design_project_documents", legacy_id: row[:document_id])
        return nil if document.nil? || row[:content].blank?

        author = author_user(row)
        document.recording.comment!(creator: author || creator, body: body_for(row, attributed: author.nil?)).recordable
      end

      # `team` + LegacyRef members résolue + compte Terranova → l'auteur réel.
      def author_user(row)
        return nil unless row[:author_type].to_s == "team"
        LegacyRef.for("members", row[:author_id])&.new_record&.user
      end

      def body_for(row, attributed:)
        parts = [ "<div>#{ERB::Util.html_escape(row[:content])}</div>" ]
        if attributed && row[:author_name].present?
          role = row[:author_type].to_s == "client" ? "porteur" : "équipe"
          parts << "<p>— #{ERB::Util.html_escape(row[:author_name])} (#{role})</p>"
        end
        parts << "<p>(résolue)</p>" if row[:resolved]
        parts.join
      end
    end
  end
end
