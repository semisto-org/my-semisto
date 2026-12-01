module Legacy
  module Structurel
    # Structurel — `task` → `Todo` sous sa Todolist.
    #
    # Colonnes legacy consommées :
    #   name            → titre du Recording
    #   task_list_id    → Todolist (via LegacyRef, FK requise)
    #   status          → completed (« completed » → coché ; pending/in_progress
    #                     → ouvert — la nuance in_progress n'a pas de champ cible)
    #   completed_at    → Todo.completed_at (fallback updated_at si coché sans date)
    #   completed_by_id → Todo.completer (Member → User, silencieux si sans accès)
    #   due_date        → Todo.due_on (enrichissable au rejeu)
    #   description + notes → Todo.notes (corps riche, paragraphes échappés)
    #   assignee_id (FK members) → TodoAssignment (hook post-persistance additif,
    #                     idempotent ; membre sans User → non résolu, healing)
    #   position        → Recording.position
    #   created_at/updated_at → posés sur le recordable à la création
    #
    # NON MAPPÉES (rapport de PR) : priority, tags (vides au snapshot),
    # time_minutes, starred_at, pinged_at/pinged_by_id, assigned_at/
    # assigned_by_id (méta d'assignation), assignee_name (dénormalisé),
    # academy_training_session_id / event_id (liens de provenance sans champ
    # cible — re-dérivables du snapshot via LegacyRef).
    class TaskImporter < BaseImporter
      def legacy_table = "tasks"
      def target_class = Todo

      private

      # Enrichissable au rejeu ; l'état coché appartient à la prod vivante
      # (jamais réécrit par enrich).
      def attributes(row)
        { due_on: row[:due_date].presence }.compact
      end

      def build_record(_attrs, row)
        list = resolve!(row, fk_column: "task_list_id", legacy_table: "task_lists", legacy_id: row[:task_list_id])
        return nil unless list

        completed = row[:status].to_s == "completed"
        Recording.compose!(
          bucket: list.recording.bucket, creator: creator, parent: list.recording,
          recordable: Todo.new(
            completed: completed,
            completed_at: (row[:completed_at].presence || row[:updated_at] if completed),
            completer: (LegacyRef.for("members", row[:completed_by_id])&.new_record&.user if completed),
            due_on: row[:due_date].presence,
            notes: notes_html(row),
            **timestamp_attributes(row)
          ),
          title: row[:name].presence || "(Tâche sans titre)", position: row[:position]
        ).recordable
      end

      # Assignation additive et idempotente, à CHAQUE passage (création + rejeu) :
      # un membre promu User entre deux runs répare l'assignation (healing).
      def after_import_row(todo, row, _ref)
        return if row[:assignee_id].blank?
        member = LegacyRef.for("members", row[:assignee_id])&.new_record
        if member&.user
          TodoAssignment.find_or_create_by!(todo: todo, user: member.user)
        else
          unresolved!(row, fk_column: "assignee_id", target_table: "members", target_legacy_id: row[:assignee_id])
        end
      end

      def notes_html(row)
        text = [ row[:description], row[:notes] ].map { |v| v.to_s.strip }.reject(&:blank?).join("\n\n")
        Flatten.paragraphs(text).presence
      end
    end
  end
end
