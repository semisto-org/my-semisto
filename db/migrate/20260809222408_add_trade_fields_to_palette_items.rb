# 7b.4-V1 T4 (ISC-490) — les colonnes métier du « tableur vivant » (PRD §6.2/§7.2) :
# approvisionnement (fournisseur, conditionnement, délai), chantier (période,
# préparation, protection, notes) et maintenance (taille, arrosage, soins,
# productivité). Tout en texte libre : c'est le remplacement des cellules GSheets,
# pas un référentiel — la normalisation viendra si un besoin la réclame.
class AddTradeFieldsToPaletteItems < ActiveRecord::Migration[8.1]
  def change
    change_table :palette_items, bulk: true do |t|
      t.string :supplier
      t.string :conditioning
      t.string :lead_time
      t.string :planting_period
      t.string :soil_preparation
      t.string :protection
      t.string :pruning
      t.string :first_year_watering
      t.string :recurring_care
      t.string :productivity
      t.text :notes
    end
  end
end
