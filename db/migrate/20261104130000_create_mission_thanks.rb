# 2026-11-04 — FOOD FOREST HEROES, étape 8 : ensemble. Les mercis entre
# membres, le Hero du mois voté par les membres (du 1er au 7, une voix
# chacun, pas pour soi, parmi ceux qui ont semé le mois écoulé, sans geste
# d'admin), le parrainage d'un nouveau Hero, « Ma semaine » (une intention
# privée) et le choix de recevoir l'e-mail du lundi.
class CreateMissionThanks < ActiveRecord::Migration[8.1]
  def change
    create_table :mission_thanks do |t|
      t.references :mission, null: false, foreign_key: { on_delete: :cascade }
      t.references :from_member, null: false, foreign_key: { to_table: :members, on_delete: :cascade }
      t.references :to_member, null: false, foreign_key: { to_table: :members, on_delete: :cascade }
      t.string :note, limit: 280
      t.timestamps
    end

    create_table :hero_month_votes do |t|
      t.references :hub, null: false, foreign_key: true
      t.date :month, null: false
      t.references :voter, null: false, foreign_key: { to_table: :members, on_delete: :cascade }
      t.references :candidate, null: false, foreign_key: { to_table: :members, on_delete: :cascade }
      t.timestamps
    end
    add_index :hero_month_votes, %i[hub_id month voter_id], unique: true

    add_reference :mission_assignments, :mentor, foreign_key: { to_table: :members, on_delete: :nullify }
    change_table :members, bulk: true do |t|
      t.text :week_intention
      t.date :week_intention_on
      t.boolean :heroes_weekly_email, null: false, default: true
    end
  end
end
