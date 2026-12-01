class CreateContactLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :contact_links do |t|
      t.references :person_contact, null: false, foreign_key: { to_table: :contacts }
      t.references :organisation_contact, null: false, foreign_key: { to_table: :contacts }
      t.timestamps
    end
    add_index :contact_links, [ :person_contact_id, :organisation_contact_id ], unique: true, name: "index_contact_links_on_pair"
  end
end
