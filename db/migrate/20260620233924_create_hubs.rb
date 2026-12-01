class CreateHubs < ActiveRecord::Migration[8.1]
  def change
    create_table :hubs do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.string :default_locale, null: false, default: "fr"
      t.string :timezone, null: false, default: "Europe/Brussels"
      t.string :country
      t.jsonb :settings, default: {}

      t.timestamps
    end
    add_index :hubs, :slug, unique: true
  end
end
