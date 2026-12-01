# ISC-1294 (#1259) — LA TRANSCRIPTION D'UN FICHIER DÉPOSÉ DANS DOCS & FILES.
#
# Les colonnes sont celles de `meeting_transcripts`, et volontairement les
# mêmes : c'est `Transcription::Pipeline` qui les écrit, à l'identique, pour un
# mémo vocal comme pour une réunion (D3 — un seul pipeline, une seule serrure).
# Le contrat commun vit dans le concern `Transcribable` ; cette table en est la
# seconde incarnation, pas une seconde mécanique.
#
# Deux colonnes seules diffèrent des réunions, et chacune dit une décision :
#   • `upload_id` remplace `schedule_entry_id` — et SANS index unique : un
#     fichier peut être retranscrit (D4), chaque passe produit son document,
#     rien ne s'écrase jamais ;
#   • `document_id` — le Document produit à l'arrivée. Nul tant que le pipeline
#     n'a pas fini ; `nullify` à la suppression du document, parce qu'un
#     document jeté à la corbeille ne doit pas emporter la trace de ce qui l'a
#     produit.
#
# `source` n'y est pas : il n'existe qu'un chemin ici (le serveur transcrit).
# La porte D8 des réunions — déposer un transcript déjà fait — est hors
# périmètre, déclarée telle dans l'issue.
class CreateUploadTranscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :upload_transcriptions do |t|
      t.references :upload, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.references :document, null: true, foreign_key: { on_delete: :nullify }

      t.string :status, null: false, default: "pending"
      t.string :error_code
      t.text :error_detail

      # Les répliques `{speaker, text}` — la forme unique que rend la fusion.
      t.jsonb :lines, null: false, default: []
      # Le plan de coupe et les tranches acquises (#1111) : c'est ce qui permet
      # à une relance de reprendre à la première tranche manquante.
      t.jsonb :work, null: false, default: {}

      t.integer :duration_seconds
      t.integer :processing_seconds
      t.datetime :processing_started_at

      t.timestamps
    end

    # Le ramassage des transcriptions abandonnées (#1092) balaie les `processing`
    # de la machine entière : l'index le rend gratuit.
    add_index :upload_transcriptions, :status
  end
end
