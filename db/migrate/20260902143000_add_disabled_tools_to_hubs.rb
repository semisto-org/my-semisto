# #1025 — un hub éteint un type d'outil chez lui.
#
# La colonne s'installe À CÔTÉ de `custom_tool_names` et pas dans `settings` :
# les noms d'outils et les outils éteints sont la même famille de réglage (« ce
# que le hub fait de son outillage »), et on les lit au même endroit, de la même
# façon. Enfouir la liste dans le sac fourre-tout `settings` aurait obligé chaque
# lecteur à connaître une clé de plus.
#
# Défaut `[]` et NOT NULL : la lecture n'a jamais à se demander si c'est nil.
# Aucun hub ne naît avec un outil éteint — la bascule est livrée vide, le geste
# appartient à l'admin.
class AddDisabledToolsToHubs < ActiveRecord::Migration[8.1]
  def change
    add_column :hubs, :disabled_tools, :jsonb, default: [], null: false
  end
end
