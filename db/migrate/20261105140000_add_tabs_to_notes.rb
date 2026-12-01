# « Mes notes » passe d'UN pad par (user, hub) à PLUSIEURS, rangés en onglets
# (demande de Mohammad, 2026-11-04). Chaque note existante devient le premier
# onglet de son propriétaire, contenu intact : on n'ajoute que le nom et le rang.
class AddTabsToNotes < ActiveRecord::Migration[8.1]
  def up
    add_column :notes, :title, :string
    add_column :notes, :position, :integer, null: false, default: 0
    remove_index :notes, [ :hub_id, :user_id ], name: "index_notes_on_hub_id_and_user_id"
    add_index :notes, [ :hub_id, :user_id, :position ]
    execute "UPDATE notes SET title = 'Mes notes' WHERE title IS NULL"
  end

  def down
    # Revenir à un seul pad : on garde le premier onglet de chacun.
    execute <<~SQL
      DELETE FROM notes n USING notes keep
      WHERE n.hub_id = keep.hub_id AND n.user_id = keep.user_id
        AND (keep.position, keep.id) < (n.position, n.id)
    SQL
    remove_index :notes, [ :hub_id, :user_id, :position ]
    add_index :notes, [ :hub_id, :user_id ], unique: true, name: "index_notes_on_hub_id_and_user_id"
    remove_column :notes, :position
    remove_column :notes, :title
  end
end
