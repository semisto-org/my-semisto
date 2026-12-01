# 2026-10-29 — la marketplace, étape 4 : une location se demande pour des
# dates. Le nombre de journées (la quantité) se déduit de la période, et deux
# locations acceptées d'un même outil ne peuvent pas se chevaucher.
class AddRentalDatesToMarketplaceOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :marketplace_orders, :starts_on, :date
    add_column :marketplace_orders, :ends_on, :date
    add_index :marketplace_orders, %i[marketplace_listing_id starts_on]
    add_check_constraint :marketplace_orders, "ends_on IS NULL OR starts_on IS NULL OR ends_on >= starts_on",
                         name: "marketplace_orders_period_ordered"
  end
end
