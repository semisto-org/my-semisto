# Administratio (finances) — RECETTES (argent entrant : ventes, subsides, cotisations,
# prestations). Repris de legacy `revenues` (métier only, sans stripe_payment_intent/
# notion). Miroir de `expenses` : HT + TVA → TTC, client (Contact), catégorie, statut,
# mode d'encaissement, pôle, dates. Hub-scopé, cents. Recette encaissée en ESPÈCES →
# crédite la caisse (lien `cash_transaction`).
class CreateRevenues < ActiveRecord::Migration[8.1]
  def change
    create_table :revenues do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :contact, null: true, foreign_key: true                              # client / payeur (opt)
      t.references :pole, null: true, foreign_key: true
      t.references :cash_transaction, null: true, foreign_key: { to_table: :transactions, on_delete: :nullify }

      t.string  :name, null: false, default: ""
      t.bigint  :amount_excl_vat_cents, null: false, default: 0
      t.string  :vat_rate, null: false, default: "0"      # recettes ASBL souvent exonérées
      t.bigint  :vat_cents, null: false, default: 0
      t.bigint  :total_incl_vat_cents, null: false, default: 0
      t.string  :category, null: false, default: ""
      t.string  :status, null: false, default: "draft"    # draft | confirmed | received
      t.string  :payment_method, null: false, default: "bank_transfer"
      t.date    :date
      t.date    :received_at
      t.text    :notes
      t.timestamps
    end
    add_index :revenues, [ :hub_id, :date ]
    add_index :revenues, [ :hub_id, :status ]
  end
end
