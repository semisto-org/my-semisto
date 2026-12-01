class PersonalReminderResource
  include Alba::Resource

  root_key :personal_reminder, :personal_reminders

  attributes :id, :title, :due_on, :completed_at, :created_at, :updated_at
  attribute(:completed) { |r| r.completed? }
end
