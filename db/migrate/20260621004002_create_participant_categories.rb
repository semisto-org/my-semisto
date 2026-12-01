class CreateParticipantCategories < ActiveRecord::Migration[8.1]
  def change
    create_table :participant_categories do |t|
      t.string :label, null: false
      t.integer :price_cents, null: false, default: 0
      t.integer :quota

      t.timestamps
    end
  end
end
