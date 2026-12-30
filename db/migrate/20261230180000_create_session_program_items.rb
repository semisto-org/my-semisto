# The « Déroulement » tab of an Academy session: its programme, day by day and
# moment by moment. A session is a project, so the moments hang on it; participants
# read the programme once the team shares it (`program_shared`).
class CreateSessionProgramItems < ActiveRecord::Migration[8.1]
  def change
    create_table :session_program_items do |t|
      t.references :project, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.date :day, null: false
      t.string :starts, limit: 5
      t.string :ends, limit: 5
      t.string :title, null: false
      t.jsonb :facilitator_ids, null: false, default: []
      t.timestamps
      t.index [ :project_id, :day ]
    end
    add_column :projects, :program_shared, :boolean, null: false, default: false
  end
end
