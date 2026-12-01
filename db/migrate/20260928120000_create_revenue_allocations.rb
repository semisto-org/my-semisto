# Une recette se VENTILE sur un ou plusieurs projets, comme une dépense
# (expense_allocations, PR #380) : montant HT affecté + note. Demande Michael
# 2026-09-28 — une facture de design devait être rattachée à son projet, et le
# formulaire ne proposait qu'une activité Academy.
#
# Reprise : chaque recette déjà rattachée (`revenues.project_id`) reçoit une
# ventilation à 100 % de son HT — les bilans ne bougent pas d'un centime.
class CreateRevenueAllocations < ActiveRecord::Migration[8.1]
  def up
    create_table :revenue_allocations do |t|
      t.references :revenue, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.bigint :amount_cents, null: false, default: 0
      t.string :note, null: false, default: ""
      t.timestamps
    end

    execute <<~SQL
      INSERT INTO revenue_allocations (revenue_id, project_id, amount_cents, note, created_at, updated_at)
      SELECT id, project_id, amount_excl_vat_cents, '', NOW(), NOW()
      FROM revenues WHERE project_id IS NOT NULL
    SQL
  end

  def down
    drop_table :revenue_allocations
  end
end
