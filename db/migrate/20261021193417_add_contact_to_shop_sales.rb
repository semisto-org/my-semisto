# 2026-10-21 (Michael) — une vente est soit une « vente comptoir » (acheteur
# anonyme, ou un simple nom en texte : `customer_label`), soit la vente d'un
# CONTACT du hub. Le contact passe aussi sur la recette générée.
class AddContactToShopSales < ActiveRecord::Migration[8.1]
  def change
    add_reference :shop_sales, :contact, foreign_key: { on_delete: :nullify }, index: true
  end
end
