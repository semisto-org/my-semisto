# #649 — le GROUPE de tâches devient une ENTITÉ (décision Michael, 2026-08-05,
# option 1). Il était un ATTRIBUT (`Todo#group_name`) : l'affichage regroupait
# par chaîne, aucune UI ne la posait, et un groupe VIDE était impossible par
# construction — on ne pouvait donc pas créer le groupe AVANT ses tâches, ce que
# fait leur « Add a group ».
#
# La table est nue : le TITRE d'un groupe vit sur son `Recording`, comme celui
# d'une liste ou d'une tâche. C'est ce qui lui fait hériter GRATUITEMENT de toute
# la spine — archivage en bloc, corbeille, recherche, activité, abonnements, API
# polymorphe et gate d'auto-complétude.
class CreateTodoGroups < ActiveRecord::Migration[8.1]
  def change
    create_table :todo_groups do |t|
      t.timestamps
    end
  end
end
