class CreateMutes < ActiveRecord::Migration[8.1]
  def change
    create_table :mutes do |t|
      # "Shhh" — muter no longer gets notifications caused by muted (ISC-44).
      t.references :muter, null: false, foreign_key: { to_table: :users }
      t.references :muted, null: false, foreign_key: { to_table: :users }

      t.timestamps
    end
    add_index :mutes, [ :muter_id, :muted_id ], unique: true
  end
end
