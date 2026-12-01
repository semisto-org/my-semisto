# #1110 (ISC-1021) — UNE VOIX PEUT ÊTRE CELLE DE QUELQU'UN QUI N'A PAS DE COMPTE.
#
# Une réunion sur trois chez Semisto a un invité extérieur ; sa voix restait
# « Voix C » pour toujours, y compris dans le compte rendu que Nova rédige.
# `contact_id` ouvre l'attribution au CRM du hub (Contacto), et l'invariant est
# posé EN BASE autant qu'en Ruby : au plus UNE désignation par voix. Une porte
# oubliée (console, import, futur contrôleur) bute donc sur Postgres, pas
# seulement sur une validation qu'on peut sauter avec `update_column`.
#
# `on_delete: :nullify` : fusionner deux contacts en double (#29) détruit le
# perdant ; une voix orpheline vaut mieux qu'un transcript qui refuse de vivre.
# `Contact#merge_into!` réassigne les voix du perdant AVANT la destruction —
# le nullify est le filet, pas le chemin.
class AddContactToMeetingTranscriptSpeakers < ActiveRecord::Migration[8.1]
  def change
    add_reference :meeting_transcript_speakers, :contact, null: true, index: true,
                  foreign_key: { on_delete: :nullify }

    add_check_constraint :meeting_transcript_speakers,
                         "num_nonnulls(user_id, contact_id) <= 1",
                         name: "transcript_speakers_une_seule_designation"
  end
end
