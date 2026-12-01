# ISC-1437/1440 (co-édition des notes de point, 2026-09-21) — LE DOCUMENT
# PARTAGÉ Yjs et son journal de mises à jour.
#
# Le serveur ne comprend PAS Yjs (anti-claim : aucune gem native) : il garde
# un instantané opaque (`state`) et les mises à jour reçues DEPUIS cet
# instantané (`collab_updates`), numérotées par document (`seq`). Un client
# qui arrive reçoit l'instantané + les mises à jour qui le suivent, les
# applique dans l'ordre, et rejoint l'état de tout le monde.
#
# `subject` est polymorphe : aujourd'hui `AgendaItem`, demain n'importe quel
# texte que deux personnes écrivent ensemble.
class CreateCollabDocs < ActiveRecord::Migration[8.1]
  def change
    create_table :collab_docs do |t|
      t.string :subject_type, null: false
      t.bigint :subject_id, null: false
      # L'instantané compacté (encodeStateAsUpdate côté client), nil au départ.
      t.binary :state
      # Le dernier `seq` contenu dans `state` : les mises à jour ≤ state_seq
      # sont mortes, celles > state_seq sont encore à rejouer.
      t.bigint :state_seq, null: false, default: 0
      # Le dernier `seq` attribué, sous verrou de ligne.
      t.bigint :last_seq, null: false, default: 0
      # Le moment où un client a été DÉSIGNÉ pour semer l'HTML existant dans le
      # document vide (ISC-1439) — un seul semeur, jamais deux.
      t.datetime :seeded_at
      t.timestamps
    end
    add_index :collab_docs, [ :subject_type, :subject_id ], unique: true

    create_table :collab_updates do |t|
      t.references :collab_doc, null: false, foreign_key: { on_delete: :cascade }
      t.bigint :seq, null: false
      t.binary :payload, null: false
      # L'identifiant de session du client émetteur : pour qu'il reconnaisse sa
      # propre mise à jour au retour et ne l'applique pas deux fois.
      t.string :client_id
      t.datetime :created_at, null: false
    end
    add_index :collab_updates, [ :collab_doc_id, :seq ], unique: true
  end
end
