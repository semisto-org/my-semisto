# 2026-10-29 — la marketplace, étape 3 : l'échange. Un membre demande, le
# vendeur accepte (le stock est réservé) ou refuse, puis l'acheteur confirme
# « Reçu » : les Semos partent à ce moment-là, ou le don est payé en ligne.
class CreateMarketplaceOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :marketplace_orders do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :marketplace_listing, null: false, foreign_key: true
      t.references :buyer, null: false, foreign_key: { to_table: :members }
      t.references :seller, null: false, foreign_key: { to_table: :members }
      t.integer :quantity, null: false, default: 1
      t.string :payment_kind, null: false
      t.integer :amount_cents, null: false
      t.string :status, null: false, default: "requested"
      t.text :message
      t.text :seller_note
      t.datetime :accepted_at
      t.datetime :refused_at
      t.datetime :received_at
      t.datetime :cancelled_at
      t.references :cancelled_by, foreign_key: { to_table: :members }, null: true
      t.references :semos_entry, foreign_key: true, null: true
      t.timestamps
    end
    add_index :marketplace_orders, %i[hub_id status]
    add_check_constraint :marketplace_orders, "quantity > 0", name: "marketplace_orders_quantity_positive"
    add_check_constraint :marketplace_orders, "amount_cents > 0", name: "marketplace_orders_amount_positive"
  end
end
