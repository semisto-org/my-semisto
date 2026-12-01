# #1061 (ISC-957/958) — LE CYCLE DE VIE D'UN DESIGN A DEUX ÉTATS QUE LA PHASE NE
# SAIT PAS DIRE.
#
# 1. « En veille ». Un chantier s'arrête : le client se tait, un permis traîne,
#    la saison passe. Décision de Michael : la veille est un DRAPEAU à côté de la
#    phase, pas une phase — le projet garde l'étape où il s'est arrêté et repart
#    exactement de là. D'où deux colonnes, et pas une valeur de plus dans
#    `DESIGN_PHASES`. La raison est INTERNE : elle ne sort jamais vers le portail.
#
# 2. « Sans suite ». Une offre refusée ou restée sans réponse doit sortir des
#    en-cours SANS que l'information se perde. Le motif, la note et la date de
#    classement vivent ici ; la sortie des listes, elle, ne coûte aucune ligne —
#    le geste archive le projet et `design_coordination_for` filtre déjà
#    `status: active`.
#
# Cinq colonnes nullables : rien à remplir sur les 37 chantiers existants, et
# `NULL` est la lecture exacte de « ni en veille, ni classé ».
class AddDesignHoldAndOutcomeToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :design_on_hold_since, :date
    add_column :projects, :design_on_hold_reason, :string
    add_column :projects, :design_outcome, :string
    add_column :projects, :design_outcome_note, :string
    add_column :projects, :design_closed_on, :date

    # Le seul index qui sert : « qu'est-ce qui dort ? » est un filtre transversal
    # à toutes les phases, et « qu'est-ce qu'on a classé ? » balaie les archivés.
    # Partiels, parce que la colonne est NULL sur l'écrasante majorité des lignes.
    add_index :projects, :design_on_hold_since, where: "design_on_hold_since IS NOT NULL"
    add_index :projects, :design_outcome, where: "design_outcome IS NOT NULL"
  end
end
