# 2026-10-28 (Michael) — UN BON SEMOS « VISITE » DONNE UN CODE PROMO. Le
# débouché nomme un type d'activité et un montant en euros ; chaque unité
# achetée crée un code à usage unique, valable pour toute activité de ce type.
class AddPromoVouchersToSemosOutlets < ActiveRecord::Migration[8.1]
  def change
    add_reference :semos_outlets, :training_type, foreign_key: true, null: true
    add_column :semos_outlets, :promo_amount_cents, :integer
    add_reference :promo_codes, :training_type, foreign_key: true, null: true
    add_reference :promo_codes, :semos_redemption, foreign_key: true, null: true
  end
end
