# Administratio (finances) — le GRAND LIVRE : une ligne = un mouvement signé sur un
# compte de trésorerie. Repris de legacy `bank_transactions` (sans la synchro bancaire).
# `amount_cents` signé : + entrée (crédit) / − sortie (débit). Le hub est atteint via le
# compte (scope_regime :hub, via: :cash_account) — pas de hub_id dupliqué.
class CreateTransactions < ActiveRecord::Migration[8.1]
  def change
    create_table :transactions do |t|
      t.references :cash_account, null: false, foreign_key: true
      t.bigint  :amount_cents, null: false, default: 0 # signé : + crédit / − débit
      t.string  :currency, null: false, default: "EUR"
      t.date    :date, null: false
      t.string  :counterpart, null: false, default: "" # tiers (nom)
      t.text    :memo                                   # libellé / communication
      t.string  :category, null: false, default: ""
      t.string  :status, null: false, default: "unmatched" # unmatched | matched | ignored
      t.string  :source, null: false, default: "manual"    # manual | cash_expense | cash_revenue
      t.timestamps
    end
    add_index :transactions, [ :cash_account_id, :date ]
  end
end
