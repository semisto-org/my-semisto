# The team a hub has in Semisto Terranova, whose map discussions its members
# read in the Messagerie. The key is given by Terranova and kept encrypted.
#
# A member is recognised over there by their addresses, so only addresses they
# proved are theirs count: a primary address changed without any proof waits
# (`users.email_unproven`) until a sign-in code sent to it comes back.
class CreateTerranovaLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :terranova_links do |t|
      t.references :hub, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.references :connected_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.text :key_ciphertext, null: false
      t.string :team_name, null: false
      t.timestamps
    end
    add_column :users, :email_unproven, :boolean, null: false, default: false
    add_column :login_codes, :sent_to, :string
  end
end
