# 2026-11-03 : une ligne de facture peut être un SÉPARATEUR (Michael : « des
# lignes qui ne soient pas des lignes de facture mais des séparateurs avec du
# texte, pour séparer différentes sections »). `item` = ligne facturée,
# `section` = titre de section, sans quantité, prix ni TVA.
class AddKindToSalesInvoiceLines < ActiveRecord::Migration[8.1]
  def change
    add_column :sales_invoice_lines, :kind, :string, default: "item", null: false
  end
end
