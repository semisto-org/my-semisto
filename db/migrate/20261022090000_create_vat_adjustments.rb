# TVA (2026-10-22) — les RÉGULARISATIONS d'une déclaration périodique. Le T2 2026
# déposé a bougé après coup (+29,50 € de TVA due) : on le régularise dans la
# déclaration suivante, en grille 61 (en faveur de l'État) ou 62 (en faveur du
# déclarant). Un montant saisi à la main, avec son motif, par structure et par
# trimestre — il entre dans les grilles, le solde et le fichier Intervat.
class CreateVatAdjustments < ActiveRecord::Migration[8.1]
  def change
    create_table :vat_adjustments do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.integer :year, null: false
      t.integer :quarter, null: false
      t.string :grid, null: false
      t.bigint :amount_cents, null: false
      t.text :reason, null: false, default: ""
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :vat_adjustments, [ :structure_id, :year, :quarter ]
    add_check_constraint :vat_adjustments, "quarter BETWEEN 1 AND 4", name: "vat_adjustments_quarter_check"
    add_check_constraint :vat_adjustments, "grid IN ('61', '62')", name: "vat_adjustments_grid_check"
    add_check_constraint :vat_adjustments, "amount_cents > 0", name: "vat_adjustments_amount_check"
  end
end
