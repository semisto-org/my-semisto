module Legacy
  module Structurel
    # Structurel — `task_list` → `Todolist` dans le todoset du porteur.
    #
    # Porteur polymorphe (taskable_type Guild / PoleProject / Academy::Training /
    # Design::Project au snapshot) → Project via LegacyRef ; le todoset est
    # installé au besoin (les projets academy/design des phases 6b/7b n'en ont
    # pas d'office — installation additive idempotente).
    #
    # Colonnes legacy consommées :
    #   name        → titre du Recording
    #   position    → Recording.position
    #   taskable_*  → projet porteur (FK requise)
    #   created_at/updated_at → posés sur le recordable à la création
    class TaskListImporter < BaseImporter
      def legacy_table = "task_lists"
      def target_class = Todolist

      private

      def attributes(_row) = {}

      def build_record(_attrs, row)
        project = resolve_porteur(row, type: row[:taskable_type], id: row[:taskable_id], fk_column: "taskable_id")
        return nil unless project

        todoset = tool_root!(project, "todoset")
        Recording.compose!(
          bucket: project, creator: creator, parent: todoset,
          recordable: Todolist.new(**timestamp_attributes(row)),
          title: row[:name].presence || "Liste", position: row[:position]
        ).recordable
      end
    end
  end
end
