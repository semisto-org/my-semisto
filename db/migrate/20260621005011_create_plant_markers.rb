class CreatePlantMarkers < ActiveRecord::Migration[8.1]
  def change
    create_table :plant_markers do |t|
      t.decimal :x, precision: 6, scale: 4, null: false
      t.decimal :y, precision: 6, scale: 4, null: false
      t.integer :number
      t.string :species_name
      t.integer :diameter_cm
      t.bigint :palette_item_id

      t.timestamps
    end
  end
end
