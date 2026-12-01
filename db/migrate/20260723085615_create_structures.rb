# Structures juridiques d'un hub (décision Michael 2026-07-23) : chaque pièce
# comptable appartient à UNE structure (ASBL…), chacune avec son régime TVA —
# la déclaration périodique ne concerne que les structures au régime normal.
# Seed : une structure par défaut par hub (nom du hub) ; pour Semisto Wallonie,
# les deux ASBL réelles (Semisto ASBL + Yggdrasil en franchise).
class CreateStructures < ActiveRecord::Migration[8.1]
  def up
    create_table :structures do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false
      t.string :enterprise_number, null: false, default: ""
      t.string :vat_regime, null: false, default: "normal" # normal | franchise
      t.boolean :default, null: false, default: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :structures, [ :hub_id, :name ], unique: true

    execute <<~SQL
      INSERT INTO structures (hub_id, name, vat_regime, "default", position, created_at, updated_at)
      SELECT id, name, 'normal', TRUE, 0, NOW(), NOW() FROM hubs
    SQL
    execute <<~SQL
      UPDATE structures SET name = 'Semisto ASBL', enterprise_number = '0790.631.657'
      WHERE hub_id = (SELECT id FROM hubs WHERE slug = 'semisto-wallonie')
    SQL
    execute <<~SQL
      INSERT INTO structures (hub_id, name, vat_regime, "default", position, created_at, updated_at)
      SELECT id, 'Jardin-forêt et Pépinière-école Yggdrasil ASBL', 'franchise', FALSE, 1, NOW(), NOW()
      FROM hubs WHERE slug = 'semisto-wallonie'
    SQL
  end

  def down
    drop_table :structures
  end
end
