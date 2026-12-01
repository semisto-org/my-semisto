class AddDesignImportFieldsToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :design_project_type, :string
    add_column :projects, :design_kind, :string
  end
end
