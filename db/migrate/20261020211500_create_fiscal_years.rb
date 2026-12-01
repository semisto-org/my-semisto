# Exercices et clôture (audit comptable 2026-10-20, priorité 2). Chaque
# STRUCTURE tient ses comptes par EXERCICE : une période (par défaut l'année
# civile) qui s'ouvre, se contrôle, puis se CLÔTURE. Clôturé, l'exercice fige
# ses pièces (aucune ne s'y crée, ne s'y modifie ni ne s'y supprime) et garde
# l'instantané de son bilan (`closing`) — c'est lui que l'AG approuve.
#
# Rouvrir reste possible (admin, avec motif) : les deux gestes vont au journal
# des pièces, d'où les deux actions ajoutées à sa contrainte.
class CreateFiscalYears < ActiveRecord::Migration[8.1]
  def change
    create_table :fiscal_years do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.string :status, null: false, default: "open"
      t.datetime :closed_at
      t.bigint :closed_by_id
      t.jsonb :closing
      t.timestamps
    end
    add_index :fiscal_years, %i[structure_id starts_on], unique: true
    add_foreign_key :fiscal_years, :users, column: :closed_by_id
    add_check_constraint :fiscal_years, "status IN ('open', 'closed')", name: "fiscal_years_status_known"
    add_check_constraint :fiscal_years, "ends_on > starts_on", name: "fiscal_years_ends_after_start"

    remove_check_constraint :finance_audit_events, name: "finance_audit_events_action_known",
      expression: "action IN ('created', 'updated', 'document_added', 'document_removed', 'deleted')"
    add_check_constraint :finance_audit_events,
      "action IN ('created', 'updated', 'document_added', 'document_removed', 'deleted', 'closed', 'reopened')",
      name: "finance_audit_events_action_known"
  end
end
