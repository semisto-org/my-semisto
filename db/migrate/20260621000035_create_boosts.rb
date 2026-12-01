class CreateBoosts < ActiveRecord::Migration[8.1]
  def change
    create_table :boosts do |t|
      t.references :boostable, polymorphic: true, null: false
      t.references :booster, null: false, foreign_key: { to_table: :users }
      t.string :content, null: false

      t.timestamps
    end
    add_index :boosts, [ :boostable_type, :boostable_id ]
  end
end
