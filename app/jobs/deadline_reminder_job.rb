# #132 (Basecamp art. 1177) — rappels d'échéances : notifie J-1 les assignés d'une
# to-do datée non terminée. Pendant to-do de ScheduleReminderJob (événements), il
# réutilise la spine calme (Recording#notify!) — « Shhh… », mutes et coalescing
# s'appliquent — et ne notifie QUE les assignés ayant coché « Rappels d'échéances ».
#
# Scheduled once a day (config/recurring.yml). Idempotent sur la journée via la
# fenêtre de coalescing.
class DeadlineReminderJob < ApplicationJob
  queue_as :default

  def perform(on: Date.current)
    due_on = on + 1 # J-1 : on rappelle la veille de l'échéance

    # ISC-132 — les CARTES datées passent par le même rappel que les to-dos : une
    # échéance est une échéance, quel que soit l'outil qui la porte.
    (due_todo_recordings(due_on).to_a + due_card_recordings(due_on)).each do |recording|
      recipients = recording.recordable.assignees.to_a.select(&:deadline_reminders?)
      next if recipients.empty?

      recording.notify!(
        kind: "reminder",
        actor: recording.creator,
        recipients: recipients,
        coalesce: 12.hours # au plus un rappel par assigné/élément sur la journée
      )
    end
  end

  private

  # Recordings de to-dos ouvertes dont l'échéance tombe demain, toujours actives.
  def due_todo_recordings(due_on)
    Recording.active
             .where(recordable_type: "Todo")
             .joins("JOIN todos t ON t.id = recordings.recordable_id")
             .where("t.due_on = ? AND t.completed = ?", due_on, false)
             .preload(:creator, recordable: :assignees)
  end

  # ISC-132 — cartes dont l'échéance tombe demain. « Ouverte » se lit ici sur la
  # COLONNE (ISC-122 : une carte n'a pas de drapeau de complétion), donc le filtre
  # se fait en Ruby après coup, avec le parent préchargé.
  def due_card_recordings(due_on)
    Recording.active
             .where(recordable_type: "Card")
             .joins("JOIN cards c ON c.id = recordings.recordable_id")
             .where("c.due_on = ?", due_on)
             .preload(:creator, parent: :recordable, recordable: :assignees)
             .reject { |recording| recording.recordable.done? }
  end
end
