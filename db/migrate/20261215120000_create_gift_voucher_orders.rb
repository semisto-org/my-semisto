# 2026-12-15 (Michael) : l'offre ENTREPRISES des bons-cadeaux Academy.
#
# Une entreprise commande des bons en nombre sur une page publique. My Semisto
# émet aussitôt la facture (Administratif), et les bons ne sont émis qu'une
# fois cette facture payée (rapprochement). Tous partent à la personne de
# contact, qui les distribue : un mot et une illustration communs, la ligne
# « Pour » laissée vide, le logo de l'entreprise imprimé sur chaque bon.
#
# Le palier de remise sur quantité (un pourcentage dès un nombre de bons) se
# règle par hub, dans Academy › Réglages › Bons-cadeaux.
class CreateGiftVoucherOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :gift_voucher_orders do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :contact, foreign_key: { on_delete: :nullify }
      t.references :sales_invoice, foreign_key: { on_delete: :nullify }
      t.string :access_token, null: false
      t.string :status, null: false, default: "ordered"
      t.string :company_name, null: false
      t.string :vat_number, null: false, default: ""
      t.string :street, null: false, default: ""
      t.string :postal_code, null: false, default: ""
      t.string :city, null: false, default: ""
      t.string :country, null: false, default: "BE"
      t.string :contact_name, null: false
      t.string :contact_email, null: false
      t.text :message, null: false, default: ""
      t.string :illustration, null: false, default: "fete"
      t.integer :discount_percent, null: false, default: 0
      t.integer :total_cents, null: false, default: 0
      t.text :invoice_error
      t.datetime :invoiced_at
      t.datetime :paid_at
      t.timestamps
      t.index :access_token, unique: true
      t.index :status
    end
    add_reference :gift_vouchers, :gift_voucher_order, foreign_key: true
    add_column :hubs, :gift_voucher_discount_threshold, :integer
    add_column :hubs, :gift_voucher_discount_percent, :integer, null: false, default: 0
  end
end
