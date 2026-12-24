# CRM lot 3 (2026-12-24): the network lists of the Contacts lens, typed
# categories beside the free tags (decision of 2026-12-24): garden contractors,
# landowners, project holders, nurseries, communes, relays.
class CreateContactLists < ActiveRecord::Migration[8.1]
  def change
    create_table :contact_lists do |t|
      t.references :hub, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :description, null: false, default: ""
      t.string :color, null: false, default: "slate"
      t.string :skills, array: true, null: false, default: []
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :contact_lists, [ :hub_id, :name ], unique: true

    create_table :contact_list_entries do |t|
      t.references :contact_list, null: false, foreign_key: { on_delete: :cascade }
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }
      t.string :skills, array: true, null: false, default: []
      t.string :note, null: false, default: ""
      t.timestamps
    end
    add_index :contact_list_entries, [ :contact_list_id, :contact_id ], unique: true
  end
end
