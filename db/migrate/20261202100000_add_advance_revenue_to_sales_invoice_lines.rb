# 2026-12-01 : déduire un ACOMPTE déjà facturé (Michael, sur la facture « Solde
# du pré-projet »). Une ligne `kind: "advance"` se retranche de la facture, à son
# taux de TVA ; elle cite la recette de l'acompte (facture Billit ou My Semisto,
# paiement enregistré) quand on l'a choisie dans la liste.
class AddAdvanceRevenueToSalesInvoiceLines < ActiveRecord::Migration[8.1]
  def change
    add_reference :sales_invoice_lines, :advance_revenue, foreign_key: { to_table: :revenues }, null: true
  end
end
