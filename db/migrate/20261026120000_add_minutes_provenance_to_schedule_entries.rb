# Compte rendu de Nova — d'OÙ il vient, et QUI l'a retouché (Michael, 2026-10-26).
#
# `nova_minutes_sources` : la matière que Nova avait sous les yeux au moment
# d'écrire (audio, retranscription, notes prises point par point…), figée à la
# rédaction — recalculée plus tard, elle dirait ce qu'on a ajouté depuis, pas
# ce que Nova a lu.
#
# `minutes_edited_by_id` / `minutes_edited_at` : la dernière main humaine passée
# sur le compte rendu, pour que « Rédigé par Nova » ne disparaisse pas en silence
# à la première retouche mais devienne « retouché par Maëlle ».
class AddMinutesProvenanceToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :nova_minutes_sources, :jsonb
    add_reference :schedule_entries, :minutes_edited_by, foreign_key: { to_table: :users, on_delete: :nullify }, null: true
    add_column :schedule_entries, :minutes_edited_at, :datetime
  end
end
