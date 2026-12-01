# ISC-837 (epic #1013) — l'outil `participant_list` s'appelle « Formation ».
#
# Le nom d'origine (« Participants ») décrivait une LISTE ; l'outil porte
# désormais la formation entière — inscriptions, séances, packs, réglages. Le
# libellé par défaut a changé de côté (`ui.tool_participant_list`), mais les
# outils déjà installés portent le nom en base, posé à l'installation : sans
# cette migration, toutes les formations existantes garderaient « Participants »
# dans le dock et en titre de page, pendant que les nouvelles diraient
# « Formation ». Deux noms pour le même outil, c'est exactement le défaut que le
# repli `ui.tool_*` avait supprimé ailleurs.
#
# On efface le nom plutôt que d'en écrire un autre : `Tool#name` nil = « suis le
# défaut », donc l'outil suivra aussi un nom personnalisé de hub
# (`Hub#custom_tool_names`) si le hub en pose un un jour. Le TITRE du recording
# racine, lui, est une donnée affichée telle quelle (le h1 de la page) : il se
# réécrit.
#
# Prudence : on ne touche QUE ce qui porte encore le nom d'origine. Un outil
# renommé à la main (« Inscriptions week-end ») est un choix humain, pas un
# défaut à corriger.
class RenameParticipantListToolsToFormation < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE recordings SET title = 'Formation'
       WHERE recordable_type = 'ParticipantList' AND title = 'Participants';
    SQL
    execute <<~SQL
      UPDATE tools SET name = NULL
       WHERE kind = 'participant_list' AND name = 'Participants';
    SQL
  end

  # Réversible : on remet le nom d'origine là où le défaut s'applique.
  def down
    execute <<~SQL
      UPDATE tools SET name = 'Participants'
       WHERE kind = 'participant_list' AND name IS NULL;
    SQL
    execute <<~SQL
      UPDATE recordings SET title = 'Participants'
       WHERE recordable_type = 'ParticipantList' AND title = 'Formation';
    SQL
  end
end
