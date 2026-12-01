module Legacy
  module Structurel
    # Structurel — `idea_list` → `Todolist` du todoset HQ (« brainstorms »,
    # matrice lot D : Card Table ou To-dos → To-dos, plus fidèle aux items votés
    # un à un). Les listes legacy n'ont AUCUN porteur (pas de FK) → HQ.
    #
    # Colonnes legacy consommées :
    #   name        → titre du Recording
    #   description → Todolist.description (corps riche)
    #   created_at/updated_at → posés sur le recordable à la création
    class IdeaListImporter < BaseImporter
      def legacy_table = "idea_lists"
      def target_class = Todolist

      private

      def attributes(_row) = {}

      def build_record(_attrs, row)
        todoset = tool_root!(hq, "todoset")
        Recording.compose!(
          bucket: hq, creator: creator, parent: todoset,
          recordable: Todolist.new(description: Flatten.paragraphs(row[:description]).presence,
                                   **timestamp_attributes(row)),
          title: row[:name].presence || "Brainstorm"
        ).recordable
      end
    end
  end
end
