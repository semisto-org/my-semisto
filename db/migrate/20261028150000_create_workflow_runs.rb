class CreateWorkflowRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :workflow_runs do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: { on_delete: :cascade }
      t.references :workflow_step, foreign_key: { on_delete: :nullify }
      t.references :workflow_action, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false
      t.string :occurrence_key, null: false
      t.date :occurrence_on
      t.datetime :due_at
      t.integer :shift_days, null: false, default: 0
      t.string :status, null: false, default: "planned"
      t.string :title, null: false
      t.bigint :todo_recording_id
      t.bigint :schedule_recording_id
      t.datetime :executed_at
      t.text :error
      t.timestamps
    end
    add_index :workflow_runs, %i[project_id workflow_action_id occurrence_key], unique: true,
              name: "index_workflow_runs_unique_occurrence"
    add_index :workflow_runs, %i[status due_at]

    add_column :projects, :workflow_started_at, :datetime
    add_column :projects, :workflow_published_at, :datetime
    add_column :projects, :workflow_roles, :jsonb, null: false, default: {}
    add_column :training_types, :workflow_roles, :jsonb, null: false, default: {}

    add_reference :training_messages, :workflow_run, foreign_key: { on_delete: :nullify }
  end
end
