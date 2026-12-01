# #549 — « Merge people » : l'email du compte absorbé reste un alias du
# survivant (décision Michael 2026-08-18, point 2).
class CreateUserEmailAliases < ActiveRecord::Migration[8.1]
  def change
    create_table :user_email_aliases do |t|
      t.references :user, null: false, foreign_key: true
      t.string :email_address, null: false
      t.timestamps
    end
    add_index :user_email_aliases, :email_address, unique: true
  end
end
