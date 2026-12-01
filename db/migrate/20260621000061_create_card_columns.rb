class CreateCardColumns < ActiveRecord::Migration[8.1]
  def change
    create_table :card_columns do |t|
      t.string :kind, null: false, default: "normal"
      t.string :color
      t.boolean :on_hold_enabled, null: false, default: false

      t.timestamps
    end
  end
end
