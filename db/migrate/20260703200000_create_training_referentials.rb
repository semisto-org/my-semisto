# Phase 6b.2a — deux référentiels hub-scopés d'Academio (couche H, ISC-204) :
#   • training_locations — les lieux de formation du hub (nom + adresse + notes) ;
#   • training_types      — les types d'activité (nom + description + couleur).
# Patron Tag/Pole/Group : donnée hub-scopée pure (belongs_to :hub, scope_regime
# :hub), PAS un recordable (aucune spine — cf. note de PR). Migration réversible.
class CreateTrainingReferentials < ActiveRecord::Migration[8.1]
  def change
    create_table :training_locations do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false
      t.string :address, null: false, default: ""
      t.text :description, null: false, default: ""
      t.timestamps
    end
    add_index :training_locations, [ :hub_id, :name ], unique: true

    create_table :training_types do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description, null: false, default: ""
      t.string :color, null: false, default: "#6B7280"
      t.timestamps
    end
    add_index :training_types, [ :hub_id, :name ], unique: true
  end
end
