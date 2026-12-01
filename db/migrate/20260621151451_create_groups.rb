class CreateGroups < ActiveRecord::Migration[8.1]
  def change
    create_table :groups do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false

      t.timestamps
    end
    add_index :groups, [ :hub_id, :name ], unique: true
  end
end
