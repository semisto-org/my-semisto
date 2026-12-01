class CreateCards < ActiveRecord::Migration[8.1]
  def change
    create_table :cards do |t|
      t.date :due_on
      t.boolean :on_hold, null: false, default: false

      t.timestamps
    end
  end
end
