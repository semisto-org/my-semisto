# Issue #372 — Administratio : les NOTES DE FRAIS KILOMÉTRIQUES (remplace la DB
# Notion + le formulaire Tally). Patron référentiel hub-scopé (PAS un recordable) :
# montants en cents, identifiant séquentiel `KM-n` par hub, statuts explicites.
# Le tarif/km est une configuration DU HUB, copiée dans la note à la soumission.
class CreateMileageClaims < ActiveRecord::Migration[8.1]
  def change
    add_column :hubs, :mileage_rate_cents, :integer, default: 42, null: false

    create_table :mileage_claims do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true          # le demandeur
      t.references :decided_by, foreign_key: { to_table: :users }  # l'admin qui a décidé
      t.references :expense, foreign_key: true                     # pièce générée au paiement

      t.integer :sequence_number, null: false                      # « KM-n » (par hub)
      t.integer :kilometers, null: false
      t.integer :rate_cents, null: false                           # copié du hub à la création
      t.integer :amount_cents, null: false, default: 0             # km × tarif (jamais saisi)
      t.string  :period, null: false, default: ""                  # texte libre, ex. « 01-03/2025 »
      t.text    :journey                                           # motif / trajet (optionnel)
      t.string  :status, null: false, default: "submitted"
      t.text    :decision_reason                                   # motif de refus (optionnel)
      t.datetime :decided_at
      t.date :paid_on

      t.timestamps
    end

    add_index :mileage_claims, %i[hub_id sequence_number], unique: true
    add_index :mileage_claims, %i[hub_id status]
  end
end
