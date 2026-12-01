# Factures de vente Billit « à traiter » (2026-10-20). Une facture émise sur
# Billit n'est pas toujours une recette nouvelle : souvent, c'est le justificatif
# d'un paiement déjà en compta (inscription Stripe, vente shop). La synchro la
# dépose donc ici, et une personne choisit : créer la recette, ou la rattacher à
# une recette existante.
class CreateBillitInvoices < ActiveRecord::Migration[8.1]
  def change
    create_table :billit_invoices do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :billit_order_id, null: false
      t.string :order_number
      t.string :kind, null: false, default: "invoice"
      t.string :title
      t.string :counterparty
      t.date :order_date
      t.boolean :paid, null: false, default: false
      t.date :paid_date
      t.bigint :amount_excl_vat_cents, null: false, default: 0
      t.bigint :vat_cents, null: false, default: 0
      t.bigint :total_incl_vat_cents, null: false, default: 0
      t.string :vat_rate
      t.string :status, null: false, default: "pending"
      t.references :revenue, foreign_key: { on_delete: :nullify }
      t.references :processed_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :processed_at
      t.timestamps
    end
    add_index :billit_invoices, %i[hub_id billit_order_id], unique: true
    add_index :billit_invoices, %i[hub_id status]
  end
end
