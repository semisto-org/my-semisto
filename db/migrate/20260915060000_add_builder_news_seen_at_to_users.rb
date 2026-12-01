# ISC-1160 (#1184) — LE POINT DES NOUVEAUTÉS.
#
# Une seule date par personne : « jusqu'où j'ai lu ». Le badge est un COMPTE
# dérivé (les demandes livrées après cette date), jamais un compteur tenu à la
# main — un compteur se désynchronise le jour où une livraison est annulée, une
# date ne peut pas mentir.
#
# Nullable, et c'est le cas intéressant : quelqu'un qui n'a jamais ouvert les
# Nouveautés voit TOUT ce qui est livré, plafonné à « 9+ ».
class AddBuilderNewsSeenAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :builder_news_seen_at, :datetime
  end
end
