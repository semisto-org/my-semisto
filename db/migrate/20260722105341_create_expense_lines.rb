# Lignes d'une dépense multi-taux : libellé + HT + taux par ligne (reprise du
# legacy expenses.vat_6/vat_12/vat_21). Sans ligne : mono-taux inchangé ; avec
# lignes : HT/TVA/TTC = somme des lignes, vat_rate = « multi ».
class CreateExpenseLines < ActiveRecord::Migration[8.1]
  def change
    create_table :expense_lines do |t|
      t.references :expense, null: false, foreign_key: true
      t.string :label, null: false, default: ""
      t.bigint :amount_excl_vat_cents, null: false, default: 0
      t.string :vat_rate, null: false, default: "21"
      t.bigint :vat_cents, null: false, default: 0
      t.timestamps
    end
  end
end
