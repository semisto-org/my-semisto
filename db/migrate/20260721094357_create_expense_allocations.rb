# Ventilation d'une dépense sur un ou plusieurs projets, avec un montant HT par
# projet (reprise de la feature legacy `expense_project_allocations`). La colonne
# `expenses.project_id` devient un miroir déprécié (= projet de la 1re ventilation,
# lue par l'API) — la source de vérité est ici. Backfill : chaque dépense déjà
# rattachée à un projet reçoit une ventilation à 100 % de son HT.
class CreateExpenseAllocations < ActiveRecord::Migration[8.1]
  def up
    create_table :expense_allocations do |t|
      t.references :expense, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.bigint :amount_cents, null: false, default: 0
      t.string :note, null: false, default: ""
      t.timestamps
    end

    execute <<~SQL
      INSERT INTO expense_allocations (expense_id, project_id, amount_cents, note, created_at, updated_at)
      SELECT id, project_id, amount_excl_vat_cents, '', NOW(), NOW()
      FROM expenses WHERE project_id IS NOT NULL
    SQL
  end

  def down
    drop_table :expense_allocations
  end
end
