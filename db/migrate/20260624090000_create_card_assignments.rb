class CreateCardAssignments < ActiveRecord::Migration[8.1]
  def change
    create_table :card_assignments do |t|
      t.references :card, null: false
      t.references :user, null: false
      t.timestamps
    end
    add_index :card_assignments, [ :card_id, :user_id ], unique: true
  end
end
