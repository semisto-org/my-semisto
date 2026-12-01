class AddColumnToTools < ActiveRecord::Migration[8.1]
  def change
    add_column :tools, :column, :integer, default: 0, null: false
    add_index :tools, [ :project_id, :column, :position ], name: "index_tools_on_project_id_and_column_and_position"
  end
end
