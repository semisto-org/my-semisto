# « À compléter » (Contacts lens, 2026-12-30): what the registrations and the
# shared mailboxes say of a card and that the card does not have yet. Somebody
# accepts or sets aside; what was set aside never comes back.
class CreateContactSuggestions < ActiveRecord::Migration[8.1]
  def change
    create_table :contact_suggestions do |t|
      t.references :hub, null: false, foreign_key: { on_delete: :cascade }
      t.references :contact, foreign_key: { on_delete: :cascade }
      t.references :organisation, foreign_key: { to_table: :contacts, on_delete: :cascade }
      t.references :decided_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :kind, null: false
      t.string :key, null: false
      t.jsonb :details, null: false, default: {}
      t.string :source, null: false
      t.string :evidence, null: false, default: ""
      t.date :seen_on
      t.string :status, null: false, default: "pending"
      t.datetime :decided_at
      t.timestamps
    end
    add_index :contact_suggestions, [ :hub_id, :key ], unique: true
    add_index :contact_suggestions, [ :hub_id, :status ]
  end
end
