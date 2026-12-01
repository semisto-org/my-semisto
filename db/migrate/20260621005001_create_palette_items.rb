class CreatePaletteItems < ActiveRecord::Migration[8.1]
  def change
    create_table :palette_items do |t|
      t.string :strata, null: false
      t.string :external_variety_id
      t.string :name, null: false
      t.string :common_name
      t.integer :quantity, null: false, default: 1
      t.integer :unit_price_cents, null: false, default: 0
      t.integer :harvest_months, array: true, null: false, default: []
      t.text :products

      t.timestamps
    end
  end
end
