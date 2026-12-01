# Référence externe d'une dépense : marqueur d'idempotence pour les imports
# automatisés (ex. « billit:{OrderID} » pour la routine factures Peppol). Indexé
# par hub pour retrouver une dépense déjà importée sans scanner les notes.
class AddExternalRefToExpenses < ActiveRecord::Migration[8.1]
  def change
    add_column :expenses, :external_ref, :string, null: false, default: ""
    add_index :expenses, [ :hub_id, :external_ref ], where: "external_ref <> ''"
  end
end
