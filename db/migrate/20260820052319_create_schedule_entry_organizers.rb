# #746 — QUI ORGANISE un événement. Distinct des participants : organiser
# n'implique pas participer (décision Michael, 2026-08-20), et l'inverse non
# plus. Deux listes indépendantes, au registre EXACT de
# `schedule_entry_participants` — même forme, mêmes gardes.
#
# `reminded_at` porte le marqueur d'idempotence du rappel J-5 : le job tourne
# tous les jours, et sans lui il re-rappellerait chaque matin des cinq derniers
# jours. Le marqueur vit sur la JOINTURE parce que c'est le couple
# (événement, organisateur) qu'on rappelle une fois — pas l'événement, pas la
# personne.
class CreateScheduleEntryOrganizers < ActiveRecord::Migration[8.1]
  def change
    create_table :schedule_entry_organizers do |t|
      t.references :schedule_entry, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.datetime :reminded_at
      t.timestamps
    end

    add_index :schedule_entry_organizers, %i[schedule_entry_id user_id],
              unique: true, name: "index_schedule_entry_organizers_uniqueness"
  end
end
