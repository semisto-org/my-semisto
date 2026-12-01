class CreatePoles < ActiveRecord::Migration[8.1]
  def change
    create_table :poles do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :canonical_key
      t.string :label, null: false
      t.boolean :enabled, null: false, default: true
      t.integer :position, null: false, default: 0

      t.timestamps
    end
    add_reference :projects, :pole, foreign_key: true
  end
end
