# Administratio (finances) — DÉPENSES (argent sortant : factures fournisseurs, salaires,
# frais). Repris de legacy `expenses` : HT + TVA (taux belge) → TTC, fournisseur, type,
# statut, mode de paiement, pôle, dates, justificatif (ActiveStorage). Hub-scopé, cents.
# Une dépense payée en ESPÈCES poste un mouvement de caisse (lien `cash_transaction`).
# Hors périmètre (scories legacy) : notion_*, stripe_fee, rebilling, bank reconciliation.
class CreateExpenses < ActiveRecord::Migration[8.1]
  def change
    create_table :expenses do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :supplier_contact, null: true, foreign_key: { to_table: :contacts } # fournisseur = Contact (opt)
      t.references :pole, null: true, foreign_key: true                                 # pôle rattaché (opt)
      t.references :cash_transaction, null: true, foreign_key: { to_table: :transactions, on_delete: :nullify } # mouvement caisse si payé cash

      t.string  :name, null: false, default: ""          # libellé / objet
      t.string  :supplier, null: false, default: ""       # fournisseur (texte libre)
      t.bigint  :amount_excl_vat_cents, null: false, default: 0 # HT
      t.string  :vat_rate, null: false, default: "21"     # 0 | 6 | 12 | 21 | exempt | intracom
      t.bigint  :vat_cents, null: false, default: 0        # TVA (calculée)
      t.bigint  :total_incl_vat_cents, null: false, default: 0 # TTC (calculé)
      t.string  :billing_zone, null: false, default: "belgium" # belgium | intra_eu | extra_eu
      t.string  :expense_type, null: false, default: "services_and_goods"
      t.string  :category, null: false, default: ""
      t.string  :status, null: false, default: "processing" # planned | processing | ready_for_payment | paid
      t.string  :payment_type, null: false, default: "bank_transfer" # bank_card | bank_transfer | cash | reimbursement | other
      t.string  :paid_by, null: false, default: ""
      t.date    :invoice_date
      t.date    :payment_date
      t.boolean :reimbursed, null: false, default: false
      t.text    :notes
      t.timestamps
    end
    add_index :expenses, [ :hub_id, :invoice_date ]
    add_index :expenses, [ :hub_id, :status ]
  end
end
