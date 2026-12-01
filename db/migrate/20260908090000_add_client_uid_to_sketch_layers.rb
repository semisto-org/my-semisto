# #751 — L'IDENTIFIANT CLIENT D'UN CALQUE CRÉÉ HORS LIGNE.
#
# Un calque dessiné sur le terrain, réseau coupé, n'a pas encore d'identifiant
# serveur : il en porte un tiré par le navigateur (UUID v4). Au retour du
# réseau, la file rejoue sa création — et un rejeu, par nature, peut passer deux
# fois (l'événement `online` qui tombe pendant que l'app se rouvre, un POST dont
# la réponse s'est perdue en route). L'index UNIQUE ci-dessous est ce qui rend
# ce doublon impossible : le contrôleur reconnaît l'UUID déjà vu et rend le
# calque existant au lieu d'en composer un second.
#
# Nullable : tous les calques créés en ligne — l'immense majorité — n'en ont pas
# besoin, et PostgreSQL considère deux NULL comme distincts dans un index unique.
class AddClientUidToSketchLayers < ActiveRecord::Migration[8.1]
  def change
    add_column :sketch_layers, :client_uid, :string
    add_index :sketch_layers, :client_uid, unique: true
  end
end
