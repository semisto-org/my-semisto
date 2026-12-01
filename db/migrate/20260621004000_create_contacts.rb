class CreateContacts < ActiveRecord::Migration[8.1]
  def change
    create_table :contacts do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :kind, null: false, default: "person"
      t.string :first_name
      t.string :last_name
      t.string :email
      t.string :phone
      t.string :organisation_name
      t.text :notes

      t.timestamps
    end
    add_index :contacts, [ :hub_id, :email ]
  end
end
