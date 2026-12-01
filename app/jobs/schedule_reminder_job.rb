# Fires participant reminders for upcoming schedule events (ISC-168).
#
# Scheduled via Solid Queue (config/recurring.yml) to run every few minutes; it
# scans for events whose reminder window has just opened and pings each
# participant exactly once per (event, reminder kind):
#
#   all-day  → 9 h le jour J
#   timed    → la veille (J-1) + 1 h avant (H-1) + perso ~15 min avant
#
# Reminders reuse the calm notification spine (Recording#notify!), so muted
# actors / "Shhh…" global silence are honoured. The notification body carries a
# "Join" link when the event has a meeting URL (Zoom/Meet), mirroring Basecamp.
class ScheduleReminderJob < ApplicationJob
  queue_as :default

  # Window each tick covers (kept wider than the schedule interval so a missed
  # tick still catches the reminder). Idempotent via the coalesce guard below.
  TICK = 15.minutes

  def perform(now: Time.current)
    # Michael, 2026-11-16: un rappel d'événement terminé n'a plus rien à dire :
    # il passe en lu tout seul, à chaque tour.
    EventReminders.expire_past!(now)

    due_recordings(now).each do |recording|
      entry = recording.recordable
      kind  = reminder_kind_due(entry, now)
      next unless kind

      # #132: respecte la case « Rappels d'événements à venir » de chaque destinataire.
      recipients = entry.participants.to_a.select(&:event_reminders?)
      next if recipients.empty?
      recording.notify!(
        kind: "reminder",
        actor: recording.creator,
        recipients: recipients,
        coalesce: 30.minutes, # one reminder per recipient/recording per window
        replace: true # 2026-11-16: le nouveau rappel remplace le précédent
      )
    end
  end

  private

  # ScheduleEntry recordings starting within the next day (covers all reminder
  # offsets) that are still active.
  def due_recordings(now)
    Recording.active
             .not_in_cancelled_activity # #995: pas de rappel pour une séance annulée
             .without_cancelled_events # ISC-1042 (#1161): ni pour un événement annulé
             .where(recordable_type: "ScheduleEntry")
             .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
             .where("se.starts_at BETWEEN ? AND ?", now - TICK, now + 1.day + TICK)
             .where("se.recurrence_role != ?", "series") # series parent never fires; its instances do
             .preload(:recordable, :creator)
  end

  # Returns the reminder kind whose trigger just opened in this tick, or nil.
  def reminder_kind_due(entry, now)
    entry.reminder_times.each_with_index do |t, idx|
      return %w[day_before hour_before quarter_before all_day][idx] || "reminder" if within_tick?(t, now)
    end
    nil
  end

  def within_tick?(time, now)
    (now - TICK..now + TICK).cover?(time)
  end
end
