# #1111 (ISC-1029) — le travail par tranches d'une transcription : le plan de
# coupe et, tranche par tranche, ce que whisper et la diarisation ont rendu.
# C'est ce qui permet à un job relancé après un redéploiement de reprendre à la
# première tranche manquante au lieu de recommencer cinq heures de calcul.
class AddWorkToMeetingTranscripts < ActiveRecord::Migration[8.1]
  def change
    add_column :meeting_transcripts, :work, :jsonb, default: {}, null: false
  end
end
