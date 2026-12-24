# The other addresses of a contact: the same person writes from school and from
# home (Michael, 2026-12-23, « on propose d'y ajouter l'adresse »).
class CreateContactEmails < ActiveRecord::Migration[8.1]
  def change
    create_table :contact_emails do |t|
      t.references :contact, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :email, null: false
      t.timestamps
      t.index %i[contact_id email], unique: true
      t.index :email
    end
  end
end
