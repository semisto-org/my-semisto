class CreateReads < ActiveRecord::Migration[8.1]
  def change
    create_table :reads do |t|
      t.references :user, null: false, foreign_key: true
      t.references :recording, null: false, foreign_key: true
      t.datetime :read_at, null: false

      t.timestamps
    end
    add_index :reads, [ :user_id, :recording_id ], unique: true
  end
end
