# 8.3b (M.4) — module COMPTOIR d'Administratio : produits (TVA, stock, prix TTC),
# ventes → lignes de vente. Une vente finalisée génère sa/ses Revenue(s) (et, si
# payée en espèces, le mouvement de caisse) via le bookkeeping existant des
# recettes — d'où la FK `revenues.shop_sale_id`. Référentiels hub-scopés (patron
# finances), exclus de l'API polymorphe.
class CreateShopComptoir < ActiveRecord::Migration[8.1]
  def change
    create_table :shop_products do |t|
      t.references :hub, null: false, foreign_key: true
      t.string  :name, null: false
      t.string  :sku
      t.text    :description
      t.integer :price_cents, null: false, default: 0    # prix de vente TTC (au comptoir)
      t.string  :vat_rate, null: false, default: "6"      # validé contre la config TVA du hub
      t.integer :stock_quantity, null: false, default: 0
      t.string  :stock_kind, null: false, default: "owned" # owned | consignment (dépôt-vente)
      t.boolean :active, null: false, default: true
      t.timestamps
    end

    create_table :shop_sales do |t|
      t.references :hub, null: false, foreign_key: true
      t.date    :sold_at, null: false
      t.string  :payment_method, null: false, default: "cash" # aligné sur Revenue::PAYMENT_METHODS
      t.string  :customer_label
      t.text    :note
      t.integer :total_cents, null: false, default: 0 # snapshot TTC (somme des lignes)
      t.timestamps
    end
    add_index :shop_sales, [ :hub_id, :sold_at ]

    create_table :shop_sale_items do |t|
      t.references :shop_sale, null: false, foreign_key: true
      t.references :shop_product, null: true, foreign_key: { on_delete: :nullify }
      t.string  :product_name, null: false # snapshot (survit à la suppression du produit)
      t.integer :quantity, null: false
      t.integer :unit_price_cents, null: false # snapshot TTC
      t.string  :vat_rate, null: false         # snapshot
      t.integer :total_cents, null: false, default: 0
      t.timestamps
    end

    # Lien vente → recette(s) générée(s). dependent: :destroy côté modèle ; la FK
    # nullify est un filet de sécurité si une recette est supprimée à la main.
    add_reference :revenues, :shop_sale, null: true, foreign_key: { on_delete: :nullify }
  end
end
