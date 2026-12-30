# The next thing to do with someone (Michael, 2026-12-24, CRM lot 1): a task of
# a project or of the collective, or a reminder of one's own, that the card shows
# until it is done. It lives where tasks live, in « Mes tâches » and My Bar.
class ContactTask < ApplicationRecord
  belongs_to :contact
  belongs_to :author, class_name: "User", optional: true
  belongs_to :recording, optional: true
  belongs_to :personal_reminder, optional: true

  # Nothing says that there is a task one may not open: a reminder is its owner's.
  def self.visible_to(user, hub)
    where(recording_id: Recording.visible_to(user, hub).active.where(recordable_type: "Todo").select(:id))
      .or(where(personal_reminder_id: PersonalReminder.for_owner(user, hub).select(:id)))
  end

  def todo = recording&.recordable
  def title = (recording || personal_reminder).title
  def done? = recording ? todo.completed? : personal_reminder.completed?
  def due_on = recording ? todo.due_on : personal_reminder.due_on

  def assignee
    recording ? todo.assignees.first : personal_reminder.user
  end

  def path
    return "/app/my/tasks" unless recording

    recording.bucket.is_a?(Library) ? "/app/tasks/todos/#{recording.id}" : "/app/projects/#{recording.bucket_id}/todos/#{recording.id}"
  end

  def place = recording && (recording.bucket.is_a?(Library) ? recording.parent.title : recording.bucket.name)

  # « Faite » on the card: the task is checked where it lives.
  def complete!(by:)
    return if done?

    recording ? todo.complete!(by: by) : personal_reminder.toggle!
  end
end
