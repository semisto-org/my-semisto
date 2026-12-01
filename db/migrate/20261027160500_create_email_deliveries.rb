# Journal des emails sortants (demande de Michael, 2026-10-27) : qui a reçu
# quoi, quand, et si l'envoi a réussi. JAMAIS le contenu : ni corps, ni sujet
# (le sujet du code de connexion porte le code lui-même).
class CreateEmailDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :email_deliveries do |t|
      t.string :recipient, null: false
      t.string :mailer, null: false
      t.string :action, null: false
      t.string :status, null: false
      t.string :reason
      t.string :error_message
      t.string :message_id
      t.datetime :created_at, null: false
    end
    add_index :email_deliveries, :created_at
    add_index :email_deliveries, [ :recipient, :created_at ]
  end
end
