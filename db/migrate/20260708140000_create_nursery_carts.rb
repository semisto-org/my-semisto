# P.2 — panier SERVEUR d'un membre (pas de localStorage) : le membre remplit son
# panier depuis le catalogue, puis le transforme en Nursery::Order au checkout.
# Member-scopé cross-hub (un panier peut agréger des lots de plusieurs pépinières —
# consolidation multi-pépinières, §4 Q5). Un seul panier actif par membre.
class CreateNurseryCarts < ActiveRecord::Migration[8.1]
  def change
    create_table :nursery_carts do |t|
      t.references :member, null: false, foreign_key: true, index: { unique: true }
      t.timestamps
    end

    create_table :nursery_cart_items do |t|
      t.references :cart, null: false, foreign_key: { to_table: :nursery_carts }
      t.references :stock_batch, null: false, foreign_key: { to_table: :nursery_stock_batches }
      t.integer :quantity, null: false, default: 1
      t.timestamps
      t.index %i[cart_id stock_batch_id], unique: true
    end
  end
end
