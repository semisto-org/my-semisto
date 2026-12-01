# Epic #355 — Phase 1. Barème de cotisation par hub : montant valide pour un type
# d'adhésion sur une période (2026 : adhérent 20 €, effectif 60 €). Patron référentiel
# (belongs_to :hub, montants en cents, pas un recordable, exclu de l'API polymorphe).
class CreateMembershipFeeRates < ActiveRecord::Migration[8.1]
  def change
    create_table :membership_fee_rates do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :membership_type, null: false
      t.bigint :amount_cents, null: false, default: 0
      t.date   :valid_from, null: false
      t.date   :valid_until # nullable = sans échéance
      t.timestamps
    end
    add_index :membership_fee_rates, [ :hub_id, :membership_type, :valid_from ]
  end
end
