class AddStartsOnToTodos < ActiveRecord::Migration[8.1]
  def change
    add_column :todos, :starts_on, :date
  end
end
