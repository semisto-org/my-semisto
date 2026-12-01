# ISC-1554→1563 — la connexion sans mot de passe. Une ligne par demande de lien :
# le lien et le code à 6 chiffres n'y vivent qu'en empreinte, jamais en clair.
class CreateLoginCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :login_codes do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :token_digest, null: false
      t.string :code_digest, null: false
      t.datetime :expires_at, null: false
      t.integer :attempts, null: false, default: 0
      t.datetime :consumed_at
      t.timestamps
    end
    add_index :login_codes, :token_digest, unique: true
    add_index :login_codes, [ :user_id, :created_at ]
  end
end
