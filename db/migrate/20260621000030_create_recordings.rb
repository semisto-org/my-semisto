class CreateRecordings < ActiveRecord::Migration[8.1]
  def change
    create_table :recordings do |t|
      t.references :bucket, null: false, foreign_key: { to_table: :projects }
      t.references :creator, null: false, foreign_key: { to_table: :users }
      t.references :parent, foreign_key: { to_table: :recordings }
      t.string :recordable_type, null: false
      t.bigint :recordable_id, null: false
      t.string :status, null: false, default: "active"
      t.integer :position
      t.string :title
      t.datetime :archived_at
      t.datetime :trashed_at

      t.timestamps
    end
    add_index :recordings, [ :recordable_type, :recordable_id ], unique: true
    add_index :recordings, [ :bucket_id, :status ]
  end
end
