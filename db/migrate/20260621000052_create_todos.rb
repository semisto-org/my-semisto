class CreateTodos < ActiveRecord::Migration[8.1]
  def change
    create_table :todos do |t|
      t.date :due_on
      t.boolean :completed, null: false, default: false
      t.datetime :completed_at
      t.references :completer, foreign_key: { to_table: :users }

      t.timestamps
    end
  end
end
