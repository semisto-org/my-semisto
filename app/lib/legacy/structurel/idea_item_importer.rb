module Legacy
  module Structurel
    # Structurel — `idea_item` → `Todo` sous sa liste de brainstorm.
    #
    # Colonnes legacy consommées :
    #   title        → titre du Recording
    #   idea_list_id → Todolist (via LegacyRef, FK requise)
    #   votes        → note riche « Votes : N » quand > 0 (pas de compteur de
    #                  votes sur Todo — les boosts de la cible sont nominatifs,
    #                  le legacy est un simple compteur anonyme, documenté)
    #   created_at/updated_at → posés sur le recordable à la création
    class IdeaItemImporter < BaseImporter
      def legacy_table = "idea_items"
      def target_class = Todo

      private

      def attributes(_row) = {}

      def build_record(_attrs, row)
        list = resolve!(row, fk_column: "idea_list_id", legacy_table: "idea_lists", legacy_id: row[:idea_list_id])
        return nil unless list

        Recording.compose!(
          bucket: list.recording.bucket, creator: creator, parent: list.recording,
          recordable: Todo.new(
            notes: (Flatten.line("Votes", row[:votes]) if row[:votes].to_i.positive?),
            **timestamp_attributes(row)
          ),
          title: row[:title].presence || "(Idée sans titre)"
        ).recordable
      end
    end
  end
end
