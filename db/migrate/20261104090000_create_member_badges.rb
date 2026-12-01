# 2026-11-04 — FOOD FOREST HEROES, étape 3 : les badges (symboliques, jamais
# de Semos, décision du 2026-11-03) et la quête du Welcome Day. Un badge se
# gagne une fois. `welcome_met_at` : un membre de l'équipe l'a rencontré en
# vrai (coché par un admin), dernière étape de la quête « Semeur ».
class CreateMemberBadges < ActiveRecord::Migration[8.1]
  def change
    create_table :member_badges do |t|
      t.references :member, null: false, foreign_key: { on_delete: :cascade }
      t.string :key, null: false
      t.datetime :awarded_at, null: false
      t.references :awarded_by, foreign_key: { to_table: :members, on_delete: :nullify }
      t.timestamps
    end
    add_index :member_badges, %i[member_id key], unique: true

    add_column :members, :welcome_met_at, :datetime
    add_reference :members, :welcome_met_by, foreign_key: { to_table: :members, on_delete: :nullify }
  end
end
