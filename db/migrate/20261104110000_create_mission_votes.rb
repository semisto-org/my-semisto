# 2026-11-04 — FOOD FOREST HEROES, étape 5 : les membres proposent des
# missions (idée de Michael). Une proposition est visible par tous les membres
# du hub, qui la soutiennent d'un « +1 » ; un admin la valide (elle devient à
# pourvoir) ou la classe avec un mot pour la personne qui l'a proposée.
class CreateMissionVotes < ActiveRecord::Migration[8.1]
  def change
    create_table :mission_votes do |t|
      t.references :mission, null: false, foreign_key: { on_delete: :cascade }
      t.references :member, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
    end
    add_index :mission_votes, %i[mission_id member_id], unique: true

    add_column :missions, :decision_note, :text
    add_column :missions, :proposed_at, :datetime
  end
end
