# Audit comptable (priorité 6) — le BUDGET ANNUEL d'une structure. Une ASBL vote
# son budget en assemblée générale (décision du 2026-09-23 : le budget se vote à
# l'AG, après l'analyse des comptes). Un budget par structure et par année, des
# lignes par pôle et par catégorie, recettes et dépenses, et l'AG qui l'a
# approuvé. Le réalisé, lui, se lit dans les pièces : rien n'est recopié ici.
class CreateBudgets < ActiveRecord::Migration[8.1]
  def change
    create_table :budgets do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.integer :year, null: false
      t.string :status, null: false, default: "draft"
      t.references :approved_by_assembly, foreign_key: { to_table: :general_assemblies }
      t.text :notes, null: false, default: ""
      t.timestamps
    end
    add_index :budgets, [ :structure_id, :year ], unique: true
    add_check_constraint :budgets, "status IN ('draft', 'approved')", name: "budgets_status_check"

    create_table :budget_lines do |t|
      t.references :budget, null: false, foreign_key: true
      t.string :kind, null: false
      t.references :pole, foreign_key: true
      t.string :category
      t.bigint :amount_cents, null: false, default: 0
      t.integer :position, null: false, default: 0
      t.text :notes, null: false, default: ""
      t.timestamps
    end
    add_check_constraint :budget_lines, "kind IN ('revenue', 'expense')", name: "budget_lines_kind_check"
    add_check_constraint :budget_lines, "amount_cents >= 0", name: "budget_lines_amount_check"
  end
end
