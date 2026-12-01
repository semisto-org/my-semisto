# Phase 6b.2 — référentiel hub-scopé d'Academio : les jours sans formation (congés,
# vacances scolaires…) du hub. Couche H, ISC-204. Patron Tag/Pole/Group +
# TrainingLocation/TrainingType : donnée hub-scopée pure (belongs_to :hub,
# scope_regime :hub), PAS un recordable (aucune spine — cf. note de PR). Legacy
# `academy/holiday` était mono-lab et trivial (une colonne `date`) ; ici un congé
# est hub-scopé et porte un libellé FR optionnel pour la lisibilité. Réversible.
class CreateTrainingHolidays < ActiveRecord::Migration[8.1]
  def change
    create_table :training_holidays do |t|
      t.references :hub, null: false, foreign_key: true
      t.date :date, null: false
      t.string :label, null: false, default: ""
      t.timestamps
    end
    add_index :training_holidays, [ :hub_id, :date ], unique: true
  end
end
