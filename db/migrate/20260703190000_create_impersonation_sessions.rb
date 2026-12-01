# ISC-240 — journal des impersonations superadmin. Une ligne par prise
# d'identité : qui (superadmin), qui il devient (target_user), dans quel hub,
# quand elle a commencé et — à la sortie explicite — quand elle s'est terminée.
# Table append-only (audit) : jamais de destruction, `ended_at` posé à la sortie.
class CreateImpersonationSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :impersonation_sessions do |t|
      t.references :superadmin, null: false, foreign_key: { to_table: :users }
      t.references :target_user, null: false, foreign_key: { to_table: :users }
      t.references :hub, null: false, foreign_key: true
      t.datetime :started_at, null: false
      t.datetime :ended_at

      t.timestamps
    end

    # Sessions ouvertes (ended_at IS NULL) : journal courant + détection des
    # sessions « oubliées » (> 24 h sans sortie, garde-fou ISC-240).
    add_index :impersonation_sessions, [ :ended_at, :started_at ]
  end
end
