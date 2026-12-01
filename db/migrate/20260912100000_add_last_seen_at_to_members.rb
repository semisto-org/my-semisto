# #1179 (ISC-1122) — LA FRAÎCHEUR MY SEMISTO, QUI N'ÉTAIT ENREGISTRÉE NULLE PART.
#
# `MySemisto::BaseController#sign_in_member` posait un cookie signé et rien
# d'autre : aucune colonne de la table `members` ne disait si la personne était
# repassée au portail. `users.last_seen_at` existe, mais c'est l'app interne —
# un porteur de jardin n'y a pas de compte.
#
# Nullable sans valeur par défaut, et c'est voulu : la colonne est VIDE pour
# tout le monde tant que chacun n'est pas revenu au portail, et l'écran le dit
# (« Compte créé, jamais venu ») plutôt que d'afficher une date fabriquée.
# Pas d'index : on lit la colonne fiche par fiche, jamais en tri ni en filtre.
class AddLastSeenAtToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :last_seen_at, :datetime
  end
end
