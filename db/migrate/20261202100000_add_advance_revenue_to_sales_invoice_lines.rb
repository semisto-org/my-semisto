# 2026-12-01 : déduire un ACOMPTE déjà facturé sur la facture de solde.
# Une ligne `kind: "advance"` se retranche de la facture, à son
# taux de TVA ; elle cite la recette de l'acompte (facture Billit ou My Semisto,
# paiement enregistré) quand on l'a choisie dans la liste.
#
# La base de la v2 est une copie de celle de la v1, où la même colonne est née
# sous un autre numéro (terranova-2026, 20261201140000). Sur une telle base, la
# colonne, son index et sa clé étrangère existent déjà : on ne pose que ce qui
# manque, sinon le déploiement s'arrête sur PG::DuplicateColumn.
class AddAdvanceRevenueToSalesInvoiceLines < ActiveRecord::Migration[8.1]
  def up
    unless column_exists?(:sales_invoice_lines, :advance_revenue_id)
      add_reference :sales_invoice_lines, :advance_revenue, null: true, index: false
    end
    unless index_exists?(:sales_invoice_lines, :advance_revenue_id)
      add_index :sales_invoice_lines, :advance_revenue_id
    end
    unless foreign_key_exists?(:sales_invoice_lines, :revenues, column: :advance_revenue_id)
      add_foreign_key :sales_invoice_lines, :revenues, column: :advance_revenue_id
    end
  end

  def down
    remove_reference :sales_invoice_lines, :advance_revenue, foreign_key: { to_table: :revenues }
  end
end
