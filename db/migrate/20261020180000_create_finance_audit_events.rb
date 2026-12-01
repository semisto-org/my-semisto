# Inaltérabilité des pièces (audit comptable 2026-10-20, priorité 1) — le JOURNAL
# des pièces comptables d'Administratif : chaque création, modification, ajout ou
# retrait de justificatif et suppression d'une dépense, d'une recette ou d'un
# mouvement y laisse une ligne, avec qui, quand, par quel chemin et ce qui a
# changé. Une suppression y garde la pièce ENTIÈRE (instantané) et son motif.
#
# Ajout seul : une ligne ne se modifie ni ne se détruit (garde au modèle), et les
# lignes d'un hub sont CHAÎNÉES (empreinte SHA-256 de la précédente, comme le
# grand livre Semos) : réécrire une ligne en base casse la chaîne, et
# `FinanceAuditEvent.verify_chain(hub)` dit où.
#
# Pas de clé étrangère vers la pièce : le journal survit à sa suppression, c'est
# tout son intérêt. Pas de clé vers l'utilisateur non plus : son nom est recopié.
class CreateFinanceAuditEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :finance_audit_events do |t|
      t.bigint :hub_id, null: false
      t.bigint :structure_id
      t.string :auditable_type, null: false
      t.bigint :auditable_id, null: false
      t.string :piece_reference
      t.string :action, null: false
      t.jsonb :changeset, null: false, default: {}
      t.jsonb :snapshot
      t.text :reason
      t.bigint :user_id
      t.string :actor_name
      t.string :source, null: false, default: "system"
      t.integer :sequence, null: false
      t.string :prev_hash, null: false
      t.string :entry_hash, null: false
      t.datetime :created_at, null: false
    end
    add_index :finance_audit_events, %i[auditable_type auditable_id], name: "index_finance_audit_events_on_auditable"
    add_index :finance_audit_events, %i[hub_id sequence], unique: true
    add_index :finance_audit_events, %i[hub_id created_at]
    add_check_constraint :finance_audit_events,
      "action IN ('created', 'updated', 'document_added', 'document_removed', 'deleted')",
      name: "finance_audit_events_action_known"
  end
end
