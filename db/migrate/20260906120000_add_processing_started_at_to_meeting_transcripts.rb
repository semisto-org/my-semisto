# #1092 — QUAND une transcription a commencé. Sans cette date, un transcript
# « en cours » n'a aucune horloge : ni l'écran ne peut dire depuis combien de
# temps le serveur y travaille, ni le ramassage ne peut distinguer un travail
# LONG (une journée d'équipe demande des heures) d'un travail MORT (le worker a
# été remplacé par un déploiement). `updated_at` ne suffit pas : il bouge à
# chaque tranche acquise, donc il dit la dernière nouvelle, pas le départ.
#
# Le rattrapage vise exactement le cas qui a ouvert l'issue : les transcripts
# restés `processing` avant cette colonne — celui de la réunion 8395, en file
# le 03/09 à 22 h 30 et jamais terminé — prennent leur `updated_at` pour date
# de départ, ce qui les rend immédiatement ramassables au lieu de rester
# « en cours » pour toujours.
class AddProcessingStartedAtToMeetingTranscripts < ActiveRecord::Migration[8.1]
  def up
    add_column :meeting_transcripts, :processing_started_at, :datetime
    execute <<~SQL.squish
      UPDATE meeting_transcripts
         SET processing_started_at = updated_at
       WHERE status = 'processing'
    SQL
  end

  def down
    remove_column :meeting_transcripts, :processing_started_at
  end
end
