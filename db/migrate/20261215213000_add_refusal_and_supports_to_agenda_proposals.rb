# Michael, 2026-12-15 : l'organisateur MOTIVE un refus (note modifiable,
# supprimable, l'auteur est prévenu) et les participants SOUTIENNENT un point
# proposé (« 👍 »). Le refus garde la proposition visible, avec sa note.
class AddRefusalAndSupportsToAgendaProposals < ActiveRecord::Migration[8.1]
  def change
    add_column :agenda_proposals, :refused_at, :datetime
    add_reference :agenda_proposals, :refused_by, foreign_key: { to_table: :users, on_delete: :nullify }
    add_column :agenda_proposals, :refusal_note, :text

    create_table :agenda_proposal_supports do |t|
      t.references :agenda_proposal, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
    end
    add_index :agenda_proposal_supports, [ :agenda_proposal_id, :user_id ], unique: true,
                                                 name: "index_agenda_proposal_supports_on_proposal_and_user"
  end
end
