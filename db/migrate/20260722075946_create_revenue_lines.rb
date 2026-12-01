# Lignes d'une recette multi-taux : libellé + HT + taux de TVA par ligne (reprise
# du legacy vat_6/vat_21 en plus générique). Une recette SANS ligne reste
# mono-taux (comportement actuel inchangé) ; dès qu'il y a des lignes, les
# totaux (HT, TVA, TTC) sont calculés depuis les lignes.
class CreateRevenueLines < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_lines do |t|
      t.references :revenue, null: false, foreign_key: true
      t.string :label, null: false, default: ""
      t.bigint :amount_excl_vat_cents, null: false, default: 0
      t.string :vat_rate, null: false, default: "21"
      t.bigint :vat_cents, null: false, default: 0
      t.timestamps
    end
  end
end
