# #807 — la corbeille des PROJETS. `status: "trashed"` existait déjà sur
# `Project` sans qu'aucune porte n'y mène ; il lui manquait la seule chose qui
# rend une corbeille utilisable : la DATE. Sans elle, ni « jeté il y a 3 jours »
# à l'écran de restauration, ni purge au bout des 30 jours (`TrashPurgeJob`),
# qui se règle exactement comme celle des recordings (`recordings.trashed_at`).
class AddTrashedAtToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :trashed_at, :datetime
    add_index :projects, :trashed_at
  end
end
