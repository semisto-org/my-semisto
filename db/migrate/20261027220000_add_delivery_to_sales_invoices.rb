# 2026-10-27 — phase 2 Billit → Recommand.eu : l'ENVOI d'une facture émise.
# Peppol quand le client y est inscrit (email de secours), email sinon ; le suivi
# de livraison tel que Recommand le rapporte. Une structure peut porter son propre
# identifiant d'entreprise Recommand (à défaut : RECOMMAND_COMPANY_ID pour la
# structure par défaut du hub).
class AddDeliveryToSalesInvoices < ActiveRecord::Migration[8.1]
  def change
    change_table :sales_invoices, bulk: true do |t|
      t.datetime :sent_at
      t.references :sent_by, foreign_key: { to_table: :users }
      t.string :delivery_channel
      t.string :delivery_address
      t.string :delivery_status
      t.jsonb :deliveries, null: false, default: []
      t.string :recommand_document_id
      t.text :delivery_error
      t.datetime :delivery_checked_at
    end
    add_index :sales_invoices, :recommand_document_id, unique: true, where: "recommand_document_id IS NOT NULL"
    add_column :structures, :recommand_company_id, :string, null: false, default: ""
  end
end
