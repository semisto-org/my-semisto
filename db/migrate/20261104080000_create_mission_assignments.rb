# 2026-11-04 — FOOD FOREST HEROES, étape 2 : qui porte la mission. Un admin
# assigne un membre ; il devient Hero quand il accepte son engagement (loi du
# 3 juillet 2005 sur les droits des volontaires : la note d'organisation et
# l'assurance). La mission se relie au projet où les Heroes pointent leurs
# heures. `hide_from_heroes` retire un membre de la liste nominative « Qui a
# semé » (son temps compte toujours dans le total collectif).
class CreateMissionAssignments < ActiveRecord::Migration[8.1]
  def change
    add_reference :missions, :project, foreign_key: { on_delete: :nullify }

    create_table :mission_assignments do |t|
      t.references :mission, null: false, foreign_key: { on_delete: :cascade }
      t.references :member, null: false, foreign_key: true
      t.references :assigned_by, foreign_key: { to_table: :members }
      t.string :status, null: false, default: "pending"
      t.datetime :engagement_accepted_at
      t.date :started_on
      t.datetime :ended_at
      t.text :end_reason
      t.text :handover_note
      t.timestamps
    end
    add_index :mission_assignments, %i[mission_id member_id], unique: true, where: "status <> 'ended'",
              name: "index_mission_assignments_one_live_per_member"

    add_column :members, :hide_from_heroes, :boolean, null: false, default: false
  end
end
