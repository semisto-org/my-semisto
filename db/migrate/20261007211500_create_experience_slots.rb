# Semisto Experience (2026-10-07) — LES CRÉNEAUX OUVERTS aux formateurs.
#
# Chaque mois, une activité au jardin-forêt pédagogique de Naninne, proposée et
# animée par un formateur (souvent junior). La coordination Academy ouvre des
# DATES ; les formateurs y feront leurs propositions (étape suivante) et la
# coordination choisira. Un créneau est un réglage du hub (comme les congés ou
# les codes promo), pas du contenu de projet : la session naît au choix.
#
# `training_types.experience` désigne le(s) type(s) d'activité qui fonctionnent
# ainsi. En prod, le type « Semisto Experience » existe déjà : on le coche.
class CreateExperienceSlots < ActiveRecord::Migration[8.1]
  def up
    add_column :training_types, :experience, :boolean, null: false, default: false

    create_table :experience_slots do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :training_type, null: false, foreign_key: true
      t.references :training_location, foreign_key: true
      t.date :date, null: false
      t.string :start_time, null: false
      t.string :end_time, null: false
      t.string :theme, null: false, default: ""
      t.text :notes, null: false, default: ""
      t.date :proposals_deadline, null: false
      t.string :status, null: false, default: "open"
      t.timestamps
    end
    add_index :experience_slots, %i[hub_id date]

    execute <<~SQL
      UPDATE training_types SET experience = TRUE WHERE LOWER(name) = 'semisto experience'
    SQL
  end

  def down
    drop_table :experience_slots
    remove_column :training_types, :experience
  end
end
