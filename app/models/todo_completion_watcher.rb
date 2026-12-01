# #600 — « Quand c'est fait → prévenir ces personnes ».
#
# Une association DÉDIÉE, et non une `Subscription` : s'abonner prévient de tout
# ce qui bouge sur la tâche (commentaires, boosts…), alors qu'ici on ne veut
# entendre QUE l'achèvement. Confondre les deux, c'est promettre le silence et
# livrer un fil.
class TodoCompletionWatcher < ApplicationRecord
  belongs_to :todo
  belongs_to :user

  validates :user_id, uniqueness: { scope: :todo_id }
end
