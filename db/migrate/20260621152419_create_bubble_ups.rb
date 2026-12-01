class CreateBubbleUps < ActiveRecord::Migration[8.1]
  def change
    create_table :bubble_ups do |t|
      t.references :user, null: false, foreign_key: true
      t.references :recording, null: false, foreign_key: true
      t.datetime :surface_at, null: false

      t.timestamps
    end
    add_index :bubble_ups, [ :user_id, :recording_id ], unique: true
  end
end
