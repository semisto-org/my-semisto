# #818 — l'adresse de qui a écrit un commentaire ENTRANT.
#
# Un entrant est écrit par quelqu'un du dehors : le plus souvent l'expéditeur du
# transfert, mais pas toujours — un tiers en copie répond aussi. Sans cette
# colonne, le fil aurait dû nommer l'entrant d'après le forward, c'est-à-dire
# parfois mentir sur son auteur ; ou d'après le créateur du recording, qui vaut
# Nova dès que l'adresse ne correspond à aucun membre.
#
# Nulle partout ailleurs : un commentaire interne ou une réponse sortante est
# écrit DANS l'app, par un compte.
class AddFromEmailToComments < ActiveRecord::Migration[8.1]
  def change
    add_column :comments, :from_email, :string
  end
end
