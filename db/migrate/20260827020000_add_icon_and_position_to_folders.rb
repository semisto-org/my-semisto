# #824 — un dossier porte son icône, et les dossiers tiennent un ordre.
#
# Chez Basecamp, un dossier se distingue par sa couleur ET son logo, et la
# rangée de dossiers se range à la main. Chez nous `folders` n'avait que `name`
# et `color` : deux dossiers de la même famille se ressemblaient, et l'ordre
# alphabétique décidait à la place de la personne.
#
# `icon` est un emoji (une chaîne courte), pas une image téléversée : le
# périmètre de l'issue le dit, et un emoji se rend sans ActiveStorage, sans
# variante, sans requête — la carte de dossier est rendue en rangée sur
# l'accueil. `position` prend `0` par défaut pour les dossiers existants ; le
# tri secondaire par nom garde alors exactement l'ordre d'avant.
class AddIconAndPositionToFolders < ActiveRecord::Migration[8.1]
  def change
    add_column :folders, :icon, :string
    add_column :folders, :position, :integer, default: 0, null: false
  end
end
