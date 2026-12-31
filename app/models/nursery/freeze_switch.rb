# Michael, 2026-10-28 : « on a désactivé les commandes en ligne à la
# pépinière ». LA PÉPINIÈRE EST GELÉE côté membre (déjà sortie du menu le
# 2026-10-14, cf. `MySemistoHelper::MY_SEMISTO_NAV`) : l'accueil ne surface plus la
# commande en cours. Les pages, le panier et les commandes restent joignables
# par leur adresse ; rien n'est supprimé.
#
# Dégeler = `ACTIF = false` (et remettre l'entrée du menu). Les tests qui
# éprouvent l'accueil d'une pépinière ouverte lèvent le gel le temps d'un test
# (`Nursery::FreezeSwitch.degeler!` / `regeler!`), comme `Plant::FreezeSwitch`.
module Nursery
  module FreezeSwitch
    ACTIVE = true

    mattr_accessor :degele, default: false

    def self.active? = ACTIVE && !degele

    def self.unfreeze! = self.degele = true
    def self.refreeze! = self.degele = false
  end
end
