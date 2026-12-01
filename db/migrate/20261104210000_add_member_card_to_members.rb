# 2026-11-04 — la carte de membre animée (refonte « forêt comestible ») : la
# plante, la couleur de fruit et la phrase que le membre choisit, et ce qu'il
# montre au verso (ses tampons, ses Semos).
class AddMemberCardToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :card_plant, :string, null: false, default: "pommier"
    add_column :members, :card_fruit, :string, null: false, default: "plum"
    add_column :members, :card_phrase, :string, limit: 90
    add_column :members, :card_show_stamps, :boolean, null: false, default: true
    add_column :members, :card_show_semos, :boolean, null: false, default: false
  end
end
