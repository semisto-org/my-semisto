# #811 — les modèles de listes portent des dates RELATIVES. Une plantation ou une
# formation refont la même vingtaine d'étapes avec le même échéancier ; sans
# décalage, il faut reposer les vingt échéances à la main à chaque usage — c'est
# exactement le travail que le modèle existe pour supprimer.
#
# NULLABLE, et c'est le sens de la colonne : un item sans décalage reste une
# tâche sans échéance. « 0 » veut dire « le jour de l'ancrage », pas « rien ».
# Le négatif est accepté et attendu (« J-7 » : préparer une semaine avant).
class AddDueOffsetDaysToTodolistTemplateItems < ActiveRecord::Migration[8.1]
  def change
    add_column :todolist_template_items, :due_offset_days, :integer
  end
end
