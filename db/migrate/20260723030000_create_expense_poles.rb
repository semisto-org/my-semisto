# Rattachement d'une dépense à PLUSIEURS pôles (reprise de la feature legacy
# `expenses.poles` varchar[], perdue à l'import qui n'avait gardé que `poles[0]`).
# La colonne `expenses.pole_id` devient un miroir déprécié (= 1er pôle de la
# jointure, lu par l'API et l'importeur) — la source de vérité est ici, exactement
# comme `expenses.project_id` l'est devenu vis-à-vis des ventilations (#380).
# Backfill : chaque dépense déjà rattachée à un pôle reçoit sa ligne de jointure.
class CreateExpensePoles < ActiveRecord::Migration[8.1]
  def up
    create_table :expense_poles do |t|
      t.references :expense, null: false, foreign_key: true
      t.references :pole, null: false, foreign_key: true
      t.timestamps
    end
    add_index :expense_poles, %i[expense_id pole_id], unique: true

    execute <<~SQL
      INSERT INTO expense_poles (expense_id, pole_id, created_at, updated_at)
      SELECT id, pole_id, NOW(), NOW()
      FROM expenses WHERE pole_id IS NOT NULL
    SQL
  end

  def down
    drop_table :expense_poles
  end
end
