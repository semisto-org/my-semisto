class CreateScheduleEntryParticipants < ActiveRecord::Migration[8.1]
  def change
    create_table :schedule_entry_participants do |t|
      t.references :schedule_entry, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true

      t.timestamps
    end
    add_index :schedule_entry_participants, [ :schedule_entry_id, :user_id ], unique: true, name: "idx_schedule_participants_unique"
  end
end
