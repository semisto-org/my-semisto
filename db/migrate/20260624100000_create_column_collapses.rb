class CreateColumnCollapses < ActiveRecord::Migration[8.1]
  def change
    create_table :column_collapses do |t|
      t.references :user, null: false
      t.references :recording, null: false
      t.timestamps
    end
    add_index :column_collapses, [ :user_id, :recording_id ], unique: true
  end
end
