# T7 Réunions (ISC-824/825, #997) — UNE VOIX détectée dans un transcript, et la
# personne à qui elle appartient. La diarisation (ou le JSON déposé) ne connaît
# que des étiquettes (`speaker_0`, « Voix A », un prénom écrit par MacWhisper) :
# cette table est le pont entre l'étiquette et un compte du hub.
#
# `embedding` — l'empreinte 512-d extraite par l'encodeur figé (eres2net, spike
# ISC-809) pour CETTE voix, dans CETTE réunion. Elle sert deux fois : à
# pré-attribuer (cosinus contre les empreintes déjà enrôlées du hub) et à
# ENRICHIR l'empreinte de la personne quand un humain confirme (D16). Vide pour
# un transcript déposé à la main — on ne fabrique pas de biométrie à partir de
# rien, et l'attribution manuelle reste possible sans elle.
#
# `recognized` + `similarity` : la trace de la pré-attribution automatique —
# c'est ce qui allume le badge « reconnue » du mockup. `confirmed_at` : le
# geste humain, qui reste le geste FINAL (D16) et vaut enrôlement.
class CreateMeetingTranscriptSpeakers < ActiveRecord::Migration[8.1]
  def change
    create_table :meeting_transcript_speakers do |t|
      t.references :meeting_transcript, null: false, foreign_key: { on_delete: :cascade }, index: false
      # L'étiquette BRUTE, telle que la source la nomme — jamais réécrite : le
      # transcript y renvoie ligne par ligne, et la réécrire casserait le lien.
      t.string :label, null: false
      t.integer :position, null: false, default: 0
      t.text :excerpt
      t.references :user, foreign_key: true
      t.jsonb :embedding
      t.boolean :recognized, null: false, default: false
      t.float :similarity
      t.datetime :confirmed_at
      t.timestamps
    end
    # Une étiquette ne désigne qu'une voix par transcript, et la lecture de la
    # modale est « les voix de ce transcript, dans l'ordre ».
    add_index :meeting_transcript_speakers, [ :meeting_transcript_id, :label ], unique: true,
              name: "index_transcript_speakers_on_transcript_and_label"
    add_index :meeting_transcript_speakers, [ :meeting_transcript_id, :position ],
              name: "index_transcript_speakers_on_transcript_and_position"
  end
end
