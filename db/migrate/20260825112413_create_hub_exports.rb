# #813 — LA RÉVERSIBILITÉ. Un hub ne pouvait pas récupérer son contenu hors de
# l'application : ni ses messages, ni ses documents, ni ses tâches, ni ses
# fichiers. Pour une ASBL, c'est un enjeu de gouvernance avant d'être une
# fonctionnalité — le jour où Terranova ne convient plus, le travail de
# l'association doit pouvoir sortir avec elle.
#
# L'export est un OBJET et non un simple téléchargement : produire l'archive d'un
# hub garni prend du temps, donc un job ; un job qui tourne doit pouvoir dire où
# il en est, donc un statut ; et une archive qui contient tout le travail d'une
# association ne doit pas rester téléchargeable indéfiniment, donc une échéance.
class CreateHubExports < ActiveRecord::Migration[8.1]
  def change
    create_table :hub_exports do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :requester, null: false, foreign_key: { to_table: :users }
      t.string :status, null: false, default: "pending"
      t.integer :recordings_count, null: false, default: 0
      t.integer :attachments_count, null: false, default: 0
      t.text :error_message
      t.datetime :completed_at
      t.datetime :expires_at
      t.timestamps
    end
    add_index :hub_exports, [ :hub_id, :created_at ]
  end
end
