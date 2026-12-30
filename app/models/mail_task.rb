# A task created from an email: in a project, among the tasks of the collective,
# or a reminder that its author alone sees.
class MailTask < ApplicationRecord
  belongs_to :mail_conversation
  belongs_to :author, class_name: "User", optional: true
  belongs_to :recording, optional: true
  belongs_to :personal_reminder, optional: true

  # Nothing says that there is a task one may not open.
  def self.visible_to(user, hub)
    where(recording_id: Recording.visible_to(user, hub).active.where(recordable_type: "Todo").select(:id))
      .or(where(personal_reminder_id: PersonalReminder.for_owner(user, hub).select(:id)))
  end

  def title = (recording || personal_reminder).title
  def done? = recording ? recording.recordable.completed? : personal_reminder.completed?

  def path
    return "/app/my/tasks" unless recording

    recording.bucket.is_a?(Library) ? "/app/tasks/todos/#{recording.id}" : "/app/projects/#{recording.bucket_id}/todos/#{recording.id}"
  end

  def place = recording && (recording.bucket.is_a?(Library) ? recording.parent.title : recording.bucket.name)
end
