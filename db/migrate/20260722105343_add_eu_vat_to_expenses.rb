# TVA intracom/import EXPLICITE (reprise legacy eu_vat_rate/eu_vat_amount) : pour
# une dépense hors zone Belgique, le taux notionnel à autoliquider est saisi et
# la TVA correspondante calculée — les grilles 55/59 de la déclaration deviennent
# exactes (fini l'estimation forfaitaire à 21 %).
class AddEuVatToExpenses < ActiveRecord::Migration[8.1]
  def change
    add_column :expenses, :eu_vat_rate, :string, null: false, default: ""
    add_column :expenses, :eu_vat_cents, :bigint, null: false, default: 0
  end
end
