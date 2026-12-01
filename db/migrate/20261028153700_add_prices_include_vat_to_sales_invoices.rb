# 2026-10-28 (Michael) — une facture peut se saisir en prix TTC : un kit vendu
# 49 € TVAC doit faire 49,00 € au total, pas 48,99 ni 49,01.
class AddPricesIncludeVatToSalesInvoices < ActiveRecord::Migration[8.1]
  def change
    add_column :sales_invoices, :prices_include_vat, :boolean, default: false, null: false
  end
end
