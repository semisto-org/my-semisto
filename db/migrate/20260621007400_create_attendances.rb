class CreateAttendances < ActiveRecord::Migration[8.1]
  def change
    create_table :attendances do |t|
      t.references :schedule_entry, null: false, foreign_key: true
      t.references :participant, null: false, foreign_key: true
      t.boolean :present, null: false, default: true

      t.timestamps
    end
    add_index :attendances, [ :schedule_entry_id, :participant_id ], unique: true
  end
end
