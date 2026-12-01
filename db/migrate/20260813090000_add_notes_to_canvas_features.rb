# F2 (retour d'usage de Michael, 2026-08-12) — « J'ai posé des éléments faune
# mais je ne sais rien spécifier à ce sujet. Par exemple, j'ai posé un point et
# je veux préciser qu'il s'agit de la présence régulière de blaireaux. »
#
# `name` existait déjà sur la table (jamais rempli : aucun écran ne l'écrivait).
# Il devient le LIBELLÉ porté sur le plan ; `notes` porte ce qui ne tient pas
# dans une étiquette — ce qu'on a observé, quand, et ce que ça implique pour la
# plantation. Une épingle de faune sans ces deux champs n'est qu'un point.
class AddNotesToCanvasFeatures < ActiveRecord::Migration[8.1]
  def change
    add_column :canvas_features, :notes, :text
  end
end
