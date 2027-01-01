# The map of Semisto Terranova a design project is the accounts of (« Ventiler sur »).
class AddTerranovaMapIdToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :terranova_map_id, :bigint
    add_index :projects, %i[hub_id terranova_map_id], unique: true, where: "terranova_map_id IS NOT NULL"
  end
end
