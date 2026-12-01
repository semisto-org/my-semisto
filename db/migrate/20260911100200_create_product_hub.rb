# ISC-1130/1131 — le hub produit « Terranova » et son projet singleton naissent
# EN PRODUCTION, au déploiement, sans qu'on ait à jouer une commande à la main.
#
# La migration appelle le MODÈLE (`Hub.product!`, `Project.builder`) au lieu de
# recopier la composition en SQL : recopiée, elle divergerait au premier
# changement, et c'est la copie — celle que personne ne relit — qui tournerait en
# prod. Les deux méthodes sont idempotentes ; rejouer la migration ne crée rien
# de second.
class CreateProductHub < ActiveRecord::Migration[8.1]
  def up
    Project.builder # compose le hub produit au passage (Hub.product!)
  end

  def down
    # On ne détruit RIEN : le hub produit porte les demandes des utilisateurs.
    # Défaire sa création effacerait le travail de gens qui n'ont rien demandé.
  end
end
