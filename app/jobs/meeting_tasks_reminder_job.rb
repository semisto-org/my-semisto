# Three days before a meeting, whoever still carries an open task from an earlier
# edition of the same type hears about it (Michael, 2026-12-24): time to do it, or
# to say it will not be done, before everyone goes through the list together.
#
# Off by default, per meeting type, like the call for topics (Michael, 2026-11-27:
# « trop de notifications »). A type that is off sets no marker: switching it on
# later still reaches its next editions. One notification per meeting and person,
# held by `tasks_reminded_at`.
class MeetingTasksReminderJob < ApplicationJob
  queue_as :default

  # In calendar days, for the reason given in `MeetingTopicsCallJob`.
  LEAD = 3.days

  def self.window_end(now = Time.current) = (now + LEAD).end_of_day

  def perform(now: Time.current)
    due_entries(now).each do |entry|
      recording = entry.recording
      next unless recording&.status == "active"

      people = carriers(entry)
      recording.notify!(kind: "meeting_tasks", actor: recording.creator, recipients: people) if people.any?
      entry.update_columns(tasks_reminded_at: now)
    end
  end

  private

  # Each person is asked for what THEY see: a task from a meeting they cannot
  # open is not theirs to sort here.
  def carriers(entry)
    entry.designatable_people.select do |user|
      Recording.visible_to(user, entry.recording.bucket.hub).exists?(id: entry.recording.id) &&
        MeetingBacklog.for(entry: entry, viewer: user).tasks_of(user).any?
    end
  end

  def due_entries(now)
    ScheduleEntry.not_cancelled.where(tasks_reminded_at: nil, meeting_mode: true)
                 .where(meeting_type_id: MeetingType.where(tasks_reminder_enabled: true).select(:id))
                 .where(starts_at: now..self.class.window_end(now))
                 .where.not(recurrence_role: "series")
                 .includes(recording: %i[creator bucket])
  end
end
