class AddIsTemplateToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :is_template, :boolean, null: false, default: false
  end
end
