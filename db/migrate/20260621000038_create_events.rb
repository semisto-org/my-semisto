class CreateEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :events do |t|
      t.references :bucket, foreign_key: { to_table: :projects }
      t.references :target, polymorphic: true, null: false
      t.references :actor, null: false, foreign_key: { to_table: :users }
      t.string :action, null: false
      t.jsonb :details, null: false, default: {}

      t.timestamps
    end
    add_index :events, [ :bucket_id, :created_at ]
  end
end
