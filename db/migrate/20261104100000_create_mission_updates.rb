# 2026-11-04 — FOOD FOREST HEROES, étape 4 : la vie d'une mission. Les
# nouvelles du mois (un mot et une photo, rappelés le 25), la pause, le
# renouvellement d'un rôle à six mois, le passage de relais et le retrait par
# un admin (motif privé), la prise de nouvelles après une longue absence.
class CreateMissionUpdates < ActiveRecord::Migration[8.1]
  def change
    create_table :mission_updates do |t|
      t.references :mission, null: false, foreign_key: { on_delete: :cascade }
      t.references :author, foreign_key: { to_table: :members, on_delete: :nullify }
      t.date :month, null: false
      t.timestamps
    end
    add_index :mission_updates, %i[mission_id created_at]

    change_table :mission_assignments, bulk: true do |t|
      t.string :end_kind
      t.references :ended_by, foreign_key: { to_table: :members, on_delete: :nullify }
      t.date :paused_until
      t.datetime :renewed_at
      t.datetime :renewal_asked_at
      t.datetime :inactivity_notified_at
    end
  end
end
