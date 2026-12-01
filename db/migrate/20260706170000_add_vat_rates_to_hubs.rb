# ISC-222 (volet TVA) — les taux de TVA deviennent une configuration PAR HUB
# (« aucun paramètre pays en dur ») au lieu de la liste belge en dur posée par
# #225/#226 dans Expense/Revenue. Défaut = taux belges (hubs existants) ; les
# clés universelles exempt/intracom restent hors config (ajoutées aux options).
class AddVatRatesToHubs < ActiveRecord::Migration[8.1]
  def change
    add_column :hubs, :vat_rates, :jsonb, null: false, default: %w[0 6 12 21]
  end
end
