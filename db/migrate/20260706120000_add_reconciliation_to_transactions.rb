# Administratio (finances) — RAPPROCHEMENT : un mouvement du grand livre peut être
# rattaché à UNE dépense OU UNE recette (lien polymorphe 1:1). Repris de legacy
# `bank_reconciliations`, simplifié au cas courant (correspondance par montant exact) :
# on lie une ligne bancaire à sa pièce comptable. `matched` (statut) reflète le lien.
class AddReconciliationToTransactions < ActiveRecord::Migration[8.1]
  def change
    change_table :transactions, bulk: true do |t|
      t.references :reconciled_document, polymorphic: true, null: true # Expense | Revenue
    end
  end
end
