# 2026-12-09 (Michael) : les bons-cadeaux Academy, ce qu'on peut offrir.
#
# Un type de bon = une place à une activité d'un type d'activité précis
# (Semisto Experience 50 €, Immersion 2 jours 260 €, Semaine Focus 980 € TVAC),
# vendu à la place : jamais de solde à gérer. `duo` propose aussi le bon pour
# deux places, à un prix duo fixé par type (Michael, 2026-12-10). Réglé dans
# Academy › Bons-cadeaux, sans développement.
class CreateGiftVoucherKinds < ActiveRecord::Migration[8.1]
  def change
    create_table :gift_voucher_kinds do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :training_type, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description, null: false, default: ""
      t.integer :price_cents, null: false
      t.string :vat_rate, null: false, default: "21"
      t.boolean :duo, null: false, default: true
      t.integer :duo_price_cents
      t.boolean :active, null: false, default: true
      t.integer :position, null: false, default: 0
      t.timestamps
    end
  end
end
