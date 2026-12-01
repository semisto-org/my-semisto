# 2026-10-28 — LA MARKETPLACE DES MEMBRES (Michael) : un membre propose aux
# autres un produit, un service ou une location en lien avec le jardin-forêt,
# en Semos et/ou contre un don en euros à Semisto. Publiée tout de suite,
# « pas encore validée » tant qu'un modérateur ne l'a pas confirmée.
class CreateMarketplaceListings < ActiveRecord::Migration[8.1]
  def change
    create_table :marketplace_listings do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :title, null: false
      t.integer :price_semos_cents
      t.integer :donation_cents
      t.string :unit
      t.integer :stock
      t.string :location_kind, null: false, default: "pickup"
      t.string :location
      t.string :status, null: false, default: "published"
      t.datetime :published_at
      t.datetime :validated_at
      t.timestamps
    end
    add_index :marketplace_listings, %i[hub_id status]
  end
end
