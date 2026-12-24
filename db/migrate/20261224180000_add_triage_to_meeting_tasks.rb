# Tasks across editions (Michael, 2026-12-24): every task still open from the
# earlier meetings of the same type is sorted when the meeting opens. Two things
# had no place yet: « abandonnée » (nobody will do it, and we say so), and the
# reminder sent to whoever still carries one, switched on per meeting type.
class AddTriageToMeetingTasks < ActiveRecord::Migration[8.1]
  def change
    add_column :meeting_actions, :abandoned_at, :datetime
    add_reference :meeting_actions, :abandoned_by, foreign_key: { to_table: :users, on_delete: :nullify }
    add_column :meeting_types, :tasks_reminder_enabled, :boolean, null: false, default: false
    add_column :schedule_entries, :tasks_reminded_at, :datetime
  end
end
