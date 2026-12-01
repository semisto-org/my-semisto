class AddGroupNameToTodos < ActiveRecord::Migration[8.1]
  def change
    add_column :todos, :group_name, :string
  end
end
