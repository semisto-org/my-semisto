# What was created from an email (Michael, 2026-12-23, lot 4): the conversation
# shows its tasks, and each task leads back to it.
class CreateMailTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_tasks do |t|
      t.references :mail_conversation, null: false, foreign_key: { on_delete: :cascade }
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      # A task of a project or of the collective, or a reminder to oneself.
      t.references :recording, foreign_key: { on_delete: :cascade }
      t.references :personal_reminder, foreign_key: { on_delete: :cascade }
      t.timestamps
      t.check_constraint "num_nonnulls(recording_id, personal_reminder_id) = 1", name: "mail_tasks_one_task"
    end
  end
end
