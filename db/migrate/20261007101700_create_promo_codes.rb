# Academy (2026-10-07) — LES CODES PROMO des inscriptions publiques.
#
# Un code est un réglage du hub (comme les types ou les lieux), activé pour une
# ou plusieurs activités. Trois façons de réduire : un pourcentage, un montant
# retiré, ou un PRIX CIBLE (« Focus sur ton jardin-forêt » : 980 € → 790 €).
# Validité et nombre d'utilisations sont optionnels.
#
# L'inscription retient le code ET le montant de la réduction calculée à ce
# moment-là (`participants.discount_cents`) : changer le code demain ne réécrit
# pas ce qu'une personne a déjà payé, et l'attendu du Bilan reste juste.
class CreatePromoCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :promo_codes do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :code, null: false
      t.string :label, null: false, default: ""
      t.string :discount_kind, null: false, default: "percent"
      t.integer :percent_off
      t.integer :amount_cents
      t.date :starts_on
      t.date :ends_on
      t.integer :max_uses
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :promo_codes, "hub_id, LOWER(code)", unique: true, name: "index_promo_codes_on_hub_id_and_lower_code"

    create_table :promo_code_activities do |t|
      t.references :promo_code, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.timestamps
    end
    add_index :promo_code_activities, %i[promo_code_id project_id], unique: true

    add_reference :participants, :promo_code, foreign_key: true
    add_column :participants, :discount_cents, :integer, null: false, default: 0
  end
end
