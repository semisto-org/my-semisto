# Factures d'ACHAT Billit (Peppol) « à traiter » (Michael, 2026-10-21 : « un bouton
# Récupérer les factures Peppol pour traiter les nouvelles : soit les transformer
# en dépenses, soit assigner une facture à une dépense existante pour qu'on ait le
# justificatif »). La file des factures de vente accueille aussi les achats : une
# facture porte sa direction (vente → recette, achat → dépense).
#
# « Les infos sur Billit nous permettent de définir les taux de TVA et le
# fournisseur » : la facture garde sa ventilation TVA (`vat_groups`, un groupe
# par taux) et l'identité du fournisseur (n° de TVA, e-mail, pays), et le contact
# gagne un n° de TVA pour qu'un fournisseur se retrouve d'une facture à l'autre.
class AddDirectionToBillitInvoices < ActiveRecord::Migration[8.1]
  def change
    change_table :billit_invoices, bulk: true do |t|
      t.string :direction, null: false, default: "income"
      t.references :expense, foreign_key: { on_delete: :nullify }
      t.jsonb :vat_groups, null: false, default: []
      t.string :counterparty_vat
      t.string :counterparty_email
      t.string :counterparty_country
      t.string :payment_reference
      t.boolean :peppol, null: false, default: false
    end
    add_index :billit_invoices, %i[hub_id direction status]

    add_column :contacts, :vat_number, :string
    add_index :contacts, %i[hub_id vat_number]
  end
end
