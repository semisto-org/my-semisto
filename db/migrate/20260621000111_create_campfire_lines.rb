class CreateCampfireLines < ActiveRecord::Migration[8.1]
  def change
    create_table :campfire_lines do |t|
      t.references :campfire, null: false, foreign_key: true
      t.references :creator, null: false, foreign_key: { to_table: :users }
      t.text :body, null: false

      t.timestamps
    end
    add_index :campfire_lines, [ :campfire_id, :created_at ]
  end
end
