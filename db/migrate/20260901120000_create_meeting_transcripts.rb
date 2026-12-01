# T7 Réunions (ISC-816, #997) — LE TRANSCRIPT d'une réunion : un par événement,
# annexe hors-spine d'un ScheduleEntry comme l'ODJ, les notes et les actions —
# pas un recordable : un transcript n'a ni fil, ni corbeille, ni recherche
# propres ; il nourrit le compte rendu (`minutes`), qui est déjà dans la spine.
#
# Deux provenances (D8), et c'est tout le sujet de la tranche :
#   • `server` — un audio est déposé, le pipeline du serveur (whisper.cpp +
#     sherpa-onnx, verdict du spike ISC-809) le transcrit et le diarise ;
#   • `uploaded` — un JSON `{speaker, text}` DÉJÀ fait (MacWhisper) est déposé
#     tel quel. Ce chemin reste ouvert même quand la chaîne serveur est absente
#     de la machine : c'est le filet de D8, jamais une voie de secours dégradée.
#
# `lines` porte le transcript lui-même : un tableau plat d'objets
# `{speaker, text, start, end}` — la forme exacte d'un export MacWhisper, aux
# horodatages près que le serveur sait produire et que le dépôt manuel n'a pas.
# `processing_seconds` alimente la pastille du mockup (« transcrit sur le
# serveur · 3 h 08 ») ; `duration_seconds`, celle de l'audio (« 5 h 12 »).
class CreateMeetingTranscripts < ActiveRecord::Migration[8.1]
  def change
    create_table :meeting_transcripts do |t|
      t.references :schedule_entry, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      # pending | processing | ready | failed | unavailable — l'état du pipeline,
      # rendu tel quel par la pastille. `unavailable` n'est PAS un échec : c'est
      # « la chaîne serveur n'est pas installée ici », et le dépôt JSON reste
      # ouvert (décision d'architecture T7 — aucun geste d'infra dans cette
      # tranche, la prod de Michael décide quand la chaîne arrive).
      t.string :status, null: false, default: "pending"
      t.string :source, null: false, default: "server"
      t.jsonb :lines, null: false, default: []
      t.integer :duration_seconds
      t.integer :processing_seconds
      # Le refus NOMMÉ du pipeline (binaire absent, ffmpeg muet, whisper en
      # erreur) : jamais une trace nue, toujours un code qu'un libellé traduit.
      t.string :error_code
      t.text :error_detail
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.timestamps
    end
  end
end
