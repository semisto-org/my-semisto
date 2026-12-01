class CreateTools < ActiveRecord::Migration[8.1]
  def change
    create_table :tools do |t|
      t.references :project, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :name
      t.integer :position, null: false, default: 0
      t.boolean :enabled, null: false, default: true
      t.references :root_recording, foreign_key: { to_table: :recordings }

      t.timestamps
    end
    add_index :tools, [ :project_id, :position ]
  end
end
