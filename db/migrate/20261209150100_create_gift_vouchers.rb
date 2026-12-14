# 2026-12-09 (Michael) : un bon-cadeau Academy acheté.
#
# L'acheteur·euse choisit un type de bon (une place, ou deux en duo), une
# illustration et un mot, puis comment le bon part : tout de suite au ou à la
# bénéficiaire, à une date et une heure précises, ou à elle-même / lui-même
# pour le remettre en main propre. Payé (Stripe Checkout, `Payment` dont le
# bon est le payable), le bon reçoit son code d'inscription ; livré, il vaut
# UN AN à partir de sa livraison.
class CreateGiftVouchers < ActiveRecord::Migration[8.1]
  def change
    create_table :gift_vouchers do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :gift_voucher_kind, null: false, foreign_key: true
      t.string :code, null: false
      t.string :access_token, null: false
      t.integer :places, null: false, default: 1
      t.integer :unit_price_cents, null: false
      t.integer :amount_cents, null: false
      t.string :buyer_name, null: false
      t.string :buyer_email, null: false
      t.string :recipient_name, null: false, default: ""
      t.string :recipient_email
      t.text :message, null: false, default: ""
      t.string :illustration, null: false, default: "fete"
      t.string :delivery, null: false, default: "now"
      t.datetime :deliver_at
      t.string :status, null: false, default: "pending"
      t.datetime :paid_at
      t.datetime :delivered_at
      t.date :expires_on
      t.datetime :reminded_at
      t.timestamps
      t.index :code, unique: true
      t.index :access_token, unique: true
      t.index %i[status deliver_at]
    end
    add_reference :promo_codes, :gift_voucher, foreign_key: true
  end
end
