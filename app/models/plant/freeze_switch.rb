# Refonte, étape 8 (Michael, 2026-10-18 : « On gèle la base de plantes ») — LA
# BASE VÉGÉTALE DE TERRANOVA EST GELÉE. Elle est partie vers Semisto Terranova
# (le Designer, terranova.semisto.org) à l'étape 7 : 604 espèces relues une à
# une là-bas. Ici, plus rien ne s'écrit, pour que les deux bases ne divergent
# pas ; tout reste lisible (fiches, tableurs, API en lecture, l'import du
# Designer qui les relit), rien n'est supprimé.
#
# Dégeler = `ACTIF = false`. Les tests qui éprouvent l'écriture lèvent le gel le
# temps d'un test (`Plant::FreezeSwitch.degeler!` / `regeler!`).
module Plant
  module FreezeSwitch
    ACTIVE = true
    # L'adresse de la base qui fait foi désormais.
    DESIGNER_URL = "https://terranova.semisto.org/plants".freeze

    mattr_accessor :degele, default: false

    def self.active? = ACTIVE && !degele

    def self.unfreeze! = self.degele = true
    def self.refreeze! = self.degele = false
  end
end
