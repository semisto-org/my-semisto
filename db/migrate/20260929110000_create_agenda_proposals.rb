# ISC-1574 — les PROPOSITIONS de points d'ordre du jour, à part des points.
# Une table dédiée plutôt qu'un état d'`AgendaItem` : la garde d'écriture de
# l'ordre du jour est « organisateurs seulement » (D2), celle d'une proposition
# est « participants et organisateurs » — deux gardes, deux modèles.
class CreateAgendaProposals < ActiveRecord::Migration[8.1]
  def change
    create_table :agenda_proposals do |t|
      t.references :schedule_entry, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.string :title, null: false
      t.text :description
      # D'où vient une proposition REPORTÉE — la réunion qui l'a renvoyée ici.
      # `nullify` : supprimer l'ancienne réunion n'efface pas la proposition.
      t.references :postponed_from, foreign_key: { to_table: :schedule_entries, on_delete: :nullify }
      t.datetime :postponed_at
      t.timestamps
    end
    add_index :agenda_proposals, [ :schedule_entry_id, :created_at ]
  end
end
