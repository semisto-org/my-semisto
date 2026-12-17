# Les décisions d'une réunion (Michael, 2026-12-17, vue réunion en cours) :
# consignées pendant la séance, rattachées à l'ÉVÉNEMENT (pas à un point),
# elles nourrissent le compte rendu et le registre des décisions du type.
class CreateMeetingDecisions < ActiveRecord::Migration[8.1]
  def change
    create_table :meeting_decisions do |t|
      t.references :schedule_entry, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.string :subject, null: false
      t.text :outcome
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :meeting_decisions, [ :schedule_entry_id, :position ]
  end
end
