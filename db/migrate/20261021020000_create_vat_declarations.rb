# TVA (audit comptable 2026-10-20, priorité 5). Deux manques de la déclaration
# périodique :
#
#   • une acquisition à l'étranger avec autoliquidation ne va pas dans la même
#     grille selon qu'il s'agit d'un BIEN venu d'un autre État membre (86) ou
#     d'un SERVICE (88) — la dépense le dit désormais (`supply_nature`) ;
#   • rien ne gardait trace d'une déclaration déposée : `vat_declarations`
#     garde, par structure et par trimestre, les grilles telles qu'elles ont été
#     déposées sur Intervat, la date du dépôt et celle du paiement. Les pièces
#     restent modifiables ; l'écran montre ce qui a bougé depuis le dépôt (à
#     régulariser dans la déclaration suivante).
class CreateVatDeclarations < ActiveRecord::Migration[8.1]
  def change
    add_column :expenses, :supply_nature, :string, null: false, default: "services"
    add_check_constraint :expenses, "supply_nature IN ('services', 'goods')", name: "expenses_supply_nature_check"

    create_table :vat_declarations do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.integer :year, null: false
      t.integer :quarter, null: false
      t.date :filed_on, null: false
      t.date :paid_on
      t.jsonb :grids, null: false, default: {}
      t.bigint :balance_cents, null: false, default: 0
      t.boolean :restitution_requested, null: false, default: false
      t.references :filed_by, foreign_key: { to_table: :users }
      t.text :notes, null: false, default: ""
      t.timestamps
    end
    add_index :vat_declarations, [ :structure_id, :year, :quarter ], unique: true
    add_check_constraint :vat_declarations, "quarter BETWEEN 1 AND 4", name: "vat_declarations_quarter_check"
  end
end
