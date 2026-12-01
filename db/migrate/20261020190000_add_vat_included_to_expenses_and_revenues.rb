# Arrondi TVA (2026-10-20) — un montant saisi TVA COMPRISE fait foi. Avant, le
# TTC était converti en HT puis recalculé (HT × taux, arrondi), et 100,00 € TTC
# à 21 % ressortait à 99,99 €. `vat_included` dit que le TTC est la saisie : la
# TVA se déduit alors du TTC (HT = TTC / (1 + taux), TVA = TTC − HT), si bien
# que le TTC reste au cent près. Défaut `false` : les pièces existantes gardent
# leurs montants, rien n'est recalculé en silence.
class AddVatIncludedToExpensesAndRevenues < ActiveRecord::Migration[8.1]
  def change
    add_column :expenses, :vat_included, :boolean, default: false, null: false
    add_column :revenues, :vat_included, :boolean, default: false, null: false
  end
end
