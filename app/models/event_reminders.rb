# Michael, 2026-11-16 : « Il n'y a rien d'avoir quatre fois une notification
# pour un seul événement. » Les rappels d'un événement du calendrier (J-5 aux
# organisateurs, la veille, 1 h avant, 15 min avant) s'empilaient : sept lignes
# dans le panneau pour deux événements.
#
# Trois règles, et c'est ici qu'elles vivent :
#   1. UNE notification de rappel par (destinataire, événement). Le rappel
#      suivant remplace le précédent (`Recording#notify!(replace: true)`) : il
#      remonte en tête, de nouveau non lu.
#   2. Un rappel d'événement TERMINÉ passe en lu tout seul (`expire_past!`,
#      appelé à chaque tour de `ScheduleReminderJob`). « Terminé » se lit comme
#      dans la My Bar (`MyBarHelper#tray_event_past?`) : réunion close, fin
#      dépassée, ou début + 1 h quand il n'y a pas de fin ; un événement d'un
#      jour entier se termine à la fin de son dernier jour.
#   3. Le passé se range une fois (`collapse_duplicates!`, tâche
#      `notifications:collapse_event_reminders`) : par (destinataire, événement),
#      seul le rappel le plus récent reste.
module EventReminders
  KIND = "reminder".freeze

  module_function

  # Les rappels qui parlent d'un événement du calendrier.
  def scope
    Notification.where(kind: KIND)
                .joins(:recording)
                .where(recordings: { recordable_type: "ScheduleEntry" })
                .joins("JOIN schedule_entries ON schedule_entries.id = recordings.recordable_id")
  end

  # Les rappels non lus d'un événement terminé.
  def past(now = Time.current)
    scope.unread.where(<<~SQL.squish, now: now, today: now.beginning_of_day)
      schedule_entries.meeting_ended_at IS NOT NULL
      OR (NOT schedule_entries.all_day
          AND COALESCE(schedule_entries.ends_at, schedule_entries.starts_at + INTERVAL '1 hour') < :now)
      OR (schedule_entries.all_day
          AND COALESCE(schedule_entries.ends_at, schedule_entries.starts_at) < :today)
    SQL
  end

  # Règle 2. `update_all` ne déclenche aucun callback : les onglets ouverts sont
  # rattrapés ici, une diffusion par (destinataire, hub) touché.
  def expire_past!(now = Time.current)
    rows = past(now).pluck("notifications.id", "notifications.recipient_id", "notifications.hub_id")
    return 0 if rows.empty?

    Notification.where(id: rows.map(&:first)).update_all(read_at: now, updated_at: now)
    broadcast(rows.map { |_, recipient_id, hub_id| [ recipient_id, hub_id ] }.uniq)
    rows.size
  end

  # Règle 3. Les rappels plus anciens qu'un autre rappel du même (destinataire,
  # événement). Le plus récent (plus grand id) est gardé.
  def duplicates
    scope.where(<<~SQL.squish)
      EXISTS (
        SELECT 1 FROM notifications newer
        WHERE newer.recipient_id = notifications.recipient_id
          AND newer.recording_id = notifications.recording_id
          AND newer.kind = notifications.kind
          AND newer.id > notifications.id
      )
    SQL
  end

  def collapse_duplicates!
    Notification.where(id: duplicates.select("notifications.id")).delete_all
  end

  def broadcast(pairs)
    users = User.where(id: pairs.map(&:first)).index_by(&:id)
    hubs = Hub.where(id: pairs.map(&:last).compact).index_by(&:id)
    pairs.each do |recipient_id, hub_id|
      user = users[recipient_id]
      hub = hubs[hub_id]
      next unless user && hub

      Notification.broadcast_new_for_you_to(user, hub)
      Notification.broadcast_count_to(user, hub)
    end
  end
end
