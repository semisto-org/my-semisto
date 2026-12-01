class CreateTodosets < ActiveRecord::Migration[8.1]
  def change
    create_table :todosets do |t|
      t.timestamps
    end
  end
end
