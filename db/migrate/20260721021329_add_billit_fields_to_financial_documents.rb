# Issue #374 — connecteur Billit (Peppol). La clé d'idempotence de l'import est
# l'`OrderID` Billit, stocké en COLONNE dédiée et indexée UNIQUE par hub : un order
# déjà importé ne peut pas être dupliqué, même en cas de course entre le job horaire
# et le backfill. `external_ref` porte l'`OrderNumber` humain (« F2026-014 ») — il
# existait déjà sur `expenses`, on l'aligne sur `revenues`.
class AddBillitFieldsToFinancialDocuments < ActiveRecord::Migration[8.1]
  def change
    add_column :revenues, :external_ref, :string

    add_column :expenses, :billit_order_id, :string
    add_column :revenues, :billit_order_id, :string

    add_index :expenses, %i[hub_id billit_order_id], unique: true, where: "billit_order_id IS NOT NULL"
    add_index :revenues, %i[hub_id billit_order_id], unique: true, where: "billit_order_id IS NOT NULL"
  end
end
