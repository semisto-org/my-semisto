# Une sous-tâche de to-do OU de carte : un `Recording` ENFANT de type Todo, le
# même objet partout (pas de table parallèle).
#
# Vivait dans `SubtasksController` ; l'API en a besoin à l'identique — position
# au pied, assignés, et l'avis aux abonnés du parent (ISC-133). Parité interface
# ↔ API, 2026-10-05 : l'écran et le jeton appellent ce point unique.
class SubtaskComposer
  PARENT_TYPES = %w[Todo Card].freeze

  def self.add!(parent, creator:, title:, due_on: nil, assignee_ids: nil)
    # 2e relecture #292 — bornés à qui voit le projet, avant toute écriture.
    TodoComposer.borner_assignes!(parent.bucket, assignee_ids)
    position = parent.children.where(recordable_type: "Todo").count
    recording = Recording.compose!(
      bucket: parent.bucket, creator: creator, parent: parent,
      recordable: Todo.new(due_on: due_on.presence), title: title, position: position
    )
    ids = Array(assignee_ids).reject(&:blank?)
    recording.recordable.assignee_ids = ids if ids.any?
    notify_added(parent, recording, creator)
    recording
  end

  # ISC-126 — persister l'ordre après un glisser : `[{ id:, position: }]`,
  # appliqué SEULEMENT aux sous-tâches du parent visé. Une id forgée pointant
  # ailleurs est ignorée en silence (même forme que `tools#reorder`).
  def self.reorder!(parent, entries)
    scoped = parent.children.where(recordable_type: "Todo").index_by(&:id)
    Recording.transaction do
      Array(entries).each do |entry|
        entry = entry.to_h.with_indifferent_access
        scoped[entry[:id].to_i]&.update!(position: entry[:position].to_i)
      end
    end
  end

  # ISC-133 — les ABONNÉS du parent sont prévenus ; l'ASSIGNÉ reçoit sa propre
  # notification d'assignation (le concern Assigning la pose à la jointure).
  # Doctrine calme (ISC-44) : un assigné qui suit aussi le parent ne reçoit PAS
  # les deux, et l'auteur ne se notifie jamais.
  def self.notify_added(parent, subtask, actor)
    assignees = subtask.recordable.assignees.to_a
    parent.notify!(kind: "subtask_added", actor: actor,
                   recipients: parent.subscriptions.map(&:user) - assignees - [ actor ])
  end
  private_class_method :notify_added
end
