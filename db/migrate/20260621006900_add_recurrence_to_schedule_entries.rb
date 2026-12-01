class AddRecurrenceToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :recurrence, :string, null: false, default: "none"
  end
end
