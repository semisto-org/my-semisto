# Référentiel GÉRÉ des catégories de dépenses/recettes (reprise du legacy
# `expense_categories`). La colonne texte `category` d'Expense/Revenue reste la
# source de vérité — le référentiel alimente la SAISIE (datalist), il n'y a pas de
# FK : aucune rupture d'API ni d'import. Seed : les valeurs distinctes déjà
# utilisées par chaque hub deviennent des entrées du référentiel.
class CreateFinanceCategories < ActiveRecord::Migration[8.1]
  def up
    create_table :finance_categories do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :label, null: false
      t.string :kind, null: false, default: "both"
      t.integer :position, null: false, default: 0
      t.boolean :enabled, null: false, default: true
      t.timestamps
    end
    add_index :finance_categories, %i[hub_id label], unique: true

    # Seed depuis l'existant : une catégorie utilisée uniquement en dépense reste
    # `expense`, uniquement en recette `revenue`, des deux côtés `both`.
    execute <<~SQL
      INSERT INTO finance_categories (hub_id, label, kind, position, enabled, created_at, updated_at)
      SELECT hub_id,
             label,
             CASE WHEN bool_or(from_expense) AND bool_or(NOT from_expense) THEN 'both'
                  WHEN bool_or(from_expense) THEN 'expense'
                  ELSE 'revenue' END,
             0, TRUE, NOW(), NOW()
      FROM (
        SELECT hub_id, btrim(category) AS label, TRUE  AS from_expense FROM expenses
          WHERE category IS NOT NULL AND btrim(category) <> ''
        UNION ALL
        SELECT hub_id, btrim(category) AS label, FALSE AS from_expense FROM revenues
          WHERE category IS NOT NULL AND btrim(category) <> ''
      ) used
      GROUP BY hub_id, label
    SQL
  end

  def down
    drop_table :finance_categories
  end
end
