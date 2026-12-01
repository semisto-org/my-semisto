module Legacy
  module Structurel
    # Structurel — `post` → `Message` dans le message_board du projet porteur.
    #
    # Colonnes legacy consommées :
    #   title            → titre du Recording
    #   body (HTML)      → Message.body (ActionText, conversion directe — les
    #                      images inline éventuelles ne sont PAS réécrites : C1,
    #                      ré-attachement binaire hors périmètre, documenté)
    #   author_id        → creator du Recording (Member → User via LegacyRef) ;
    #                      auteur sans accès Terranova → creator d'import
    #                      (fallback documenté, l'attribution fine est dans le
    #                      snapshot)
    #   projectable_*    → projet porteur (via LegacyRef, FK requise) ; le
    #                      message_board est installé au besoin (les projets
    #                      design n'en ont pas d'office)
    #   created_at/updated_at → posés sur le recordable à la création
    class PostImporter < BaseImporter
      def legacy_table = "posts"
      def target_class = Message

      private

      def attributes(_row) = {}

      def build_record(_attrs, row)
        project = resolve_porteur(row, type: row[:projectable_type], id: row[:projectable_id], fk_column: "projectable_id")
        return nil unless project

        board = tool_root!(project, "message_board")
        author = LegacyRef.for("members", row[:author_id])&.new_record&.user || creator
        Recording.compose!(
          bucket: project, creator: author, parent: board,
          recordable: Message.new(body: row[:body], **timestamp_attributes(row)),
          title: row[:title].presence || "Annonce"
        ).recordable
      end
    end
  end
end
