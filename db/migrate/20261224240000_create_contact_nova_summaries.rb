# « Où en est-on avec X » (CRM lot 4, 2026-12-24): one summary per contact,
# written by Nova from what everyone with the Contacts lens reads on the card,
# asked by a person and read again by people.
class CreateContactNovaSummaries < ActiveRecord::Migration[8.1]
  def change
    create_table :contact_nova_summaries do |t|
      t.references :contact, null: false, foreign_key: true, index: { unique: true }
      t.references :asker, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :status, null: false, default: "working"
      t.text :body
      t.datetime :read_until
      t.timestamps
    end
  end
end
