# 2026-10-27 — Billit → Recommand.eu : les factures de vente s'émettent dans
# Administratif. Une facture porte son numéro légal (attribué à l'émission, suite
# continue par structure), une copie figée du client, ses lignes, son PDF et la
# recette qu'elle justifie. Les contacts reçoivent une adresse postale structurée
# (Peppol exige rue, code postal, ville, pays de l'acheteur).
class CreateSalesInvoices < ActiveRecord::Migration[8.1]
  def change
    change_table :contacts, bulk: true do |t|
      t.string :street, default: "", null: false
      t.string :postal_code, default: "", null: false
      t.string :city, default: "", null: false
      t.string :country, default: "", null: false
    end

    add_column :structures, :next_invoice_number, :integer, default: 1, null: false

    create_table :sales_invoices do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.references :contact, foreign_key: true
      t.references :revenue, foreign_key: true
      t.references :pole, foreign_key: true
      t.references :credited_invoice, foreign_key: { to_table: :sales_invoices }
      t.references :created_by, foreign_key: { to_table: :users }
      t.references :issued_by, foreign_key: { to_table: :users }
      t.string :kind, default: "invoice", null: false
      t.string :status, default: "draft", null: false
      t.string :title, default: "", null: false
      t.integer :number
      t.date :issue_date
      t.date :due_date
      t.datetime :issued_at
      t.string :buyer_name, default: "", null: false
      t.string :buyer_vat_number, default: "", null: false
      t.string :buyer_street, default: "", null: false
      t.string :buyer_postal_code, default: "", null: false
      t.string :buyer_city, default: "", null: false
      t.string :buyer_country, default: "BE", null: false
      t.string :buyer_email, default: "", null: false
      t.string :buyer_reference, default: "", null: false
      t.text :note, default: "", null: false
      t.bigint :amount_excl_vat_cents, default: 0, null: false
      t.bigint :vat_cents, default: 0, null: false
      t.bigint :total_incl_vat_cents, default: 0, null: false
      t.timestamps
    end
    add_index :sales_invoices, %i[structure_id number], unique: true, where: "number IS NOT NULL"
    add_index :sales_invoices, %i[hub_id status]

    create_table :sales_invoice_lines do |t|
      t.references :sales_invoice, null: false, foreign_key: true
      t.integer :position, default: 0, null: false
      t.string :description, default: "", null: false
      t.decimal :quantity, precision: 12, scale: 3, default: 1, null: false
      t.bigint :unit_price_cents, default: 0, null: false
      t.string :vat_rate, default: "21", null: false
      t.bigint :amount_excl_vat_cents, default: 0, null: false
      t.bigint :vat_cents, default: 0, null: false
      t.timestamps
    end
  end
end
