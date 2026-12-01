# `calendar_shows` a été créé hier pour le seul calendrier. Les To-dos ont besoin
# du même mécanisme pour « Voir comme… » (En liste / En cartes), et demain un
# autre outil l'aura : la colonne prend donc un nom qui ne ment pas.
#
# En DEUX TEMPS, pas par un renommage. `main` déploie en production : pendant un
# redémarrage, l'ancien code tourne encore quelques secondes contre le nouveau
# schéma. Un `rename_column` lui ferait chercher une colonne disparue — 500 sur
# toute page qui lit un utilisateur. On AJOUTE, on recopie, et l'ancienne colonne
# reste jusqu'à ce que plus aucun code ne la nomme (issue de suivi).
class AddViewPreferencesToUsers < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :view_preferences, :jsonb, null: false, default: {}
    execute "UPDATE users SET view_preferences = COALESCE(calendar_shows, '{}'::jsonb)"
  end

  def down
    remove_column :users, :view_preferences
  end
end
